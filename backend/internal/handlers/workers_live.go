// More News — Monitorización en tiempo real de los traductores.
//
// El panel System Status enseña cuántos workers hay de verdad (no los que dice
// la configuración), a qué velocidad va cada uno y permite añadir o quitar
// instancias sin tocar la consola.
//
// La parte de plataforma (systemd / SCM) vive en service_*.go:
//   - backend/internal/handlers/service_other.go   (systemd, Linux)
//   - backend/internal/handlers/service_windows.go (SCM, Windows)
//
// SPDX-License-Identifier: MIT
package handlers

import (
	"context"
	"log"
	"net/http"
	"sort"
	"strconv"
	"time"

	"github.com/Dinamicas-Electronicas/more-news/backend/internal/db"
	"github.com/gin-gonic/gin"
)

// translatorInstance es una instancia real del traductor (unidad systemd o
// servicio), no el número configurado.
type translatorInstance struct {
	ID    string `json:"id"`
	State string `json:"state"`
}

// translatorWorkerStat es la actividad de un worker según translation_stats.
type translatorWorkerStat struct {
	ID         string  `json:"id"`
	State      string  `json:"state"`
	Items5m    int64   `json:"items_5m"`
	Items10m   int64   `json:"items_10m"`
	RatePerMin float64 `json:"rate_per_min"`
	LastSeenS  int64   `json:"last_seen_s"`
}

type translatorLiveResponse struct {
	Mode       string                 `json:"mode"`       // native
	PackReady  bool                   `json:"pack_ready"` // modelo NLLB presente
	Configured int                    `json:"configured"` // config.translator_workers
	Capacity   int                    `json:"capacity"`   // máximo que cabe en RAM (0 = sin límite)
	Instances  []translatorInstance   `json:"instances"`  // lo que corre de verdad
	Workers    []translatorWorkerStat `json:"workers"`    // ritmo por worker
	Queue      int64                  `json:"queue"`      // traducciones pendientes
	Done       int64                  `json:"done"`
	Error      int64                  `json:"error"`
	RatePerMin float64                `json:"rate_per_min"`
	Last5Min   int64                  `json:"last_5min"`
}

// maxTranslatorWorkers es el techo que acepta el API. Cada instancia carga su
// propia copia de NLLB (~1,8 GiB de pico con MAX_SEQ_PER_CALL=8), así que el
// límite real lo pone la RAM del equipo; el panel avisa antes de subir.
const maxTranslatorWorkers = 16

// GetWorkersLive devuelve el estado real del traductor para el panel.
func GetWorkersLive(c *gin.Context) {
	c.JSON(http.StatusOK, collectTranslatorLive(c.Request.Context()))
}

// ScaleWorkers pone el número de workers al que pide el panel. Es idempotente:
// arranca las instancias que faltan y para las que sobran.
func ScaleWorkers(c *gin.Context) {
	var req struct {
		Workers int `json:"workers"`
	}
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Petición inválida", "message": err.Error()})
		return
	}
	if req.Workers < 1 || req.Workers > maxTranslatorWorkers {
		c.JSON(http.StatusBadRequest, gin.H{
			"error":   "Número de workers fuera de rango",
			"message": "Debe estar entre 1 y " + strconv.Itoa(maxTranslatorWorkers),
		})
		return
	}

	// Cada instancia reserva ~1,8 GiB de pico: no se arrancan más de las que
	// caben en la RAM libre, aunque la configuración pida más.
	warning := ""
	if capacity := translatorCapacity(); capacity > 0 && req.Workers > capacity {
		warning = "Solo caben " + strconv.Itoa(capacity) + " worker(s) con la RAM disponible; se han arrancado " +
			strconv.Itoa(capacity) + "."
		req.Workers = capacity
	}

	started, stopped, err := ensureTranslatorInstances(req.Workers)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{
			"error":   "No se pudieron ajustar los workers",
			"message": err.Error(),
			"live":    collectTranslatorLive(c.Request.Context()),
		})
		return
	}

	setConfigValue("translator_workers", strconv.Itoa(req.Workers))
	if req.Workers > 0 {
		setConfigValue("translator_status", "running")
	}

	c.JSON(http.StatusOK, gin.H{
		"message":    "Workers ajustados",
		"started":    started,
		"stopped":    stopped,
		"configured": req.Workers,
		"warning":    warning,
		"live":       collectTranslatorLive(c.Request.Context()),
	})
}

// StartTranslatorReconciler mantiene el número de instancias igual a la
// configuración. Es lo que hace que el ajuste sobreviva a un reinicio: en
// systemd cada instancia extra se arranca por nombre, sin ficheros enable.
func StartTranslatorReconciler(ctx context.Context) {
	go func() {
		// Margen para que Postgres y systemd estén listos tras el arranque.
		select {
		case <-ctx.Done():
			return
		case <-time.After(45 * time.Second):
		}
		for {
			desired := configuredTranslatorWorkers(ctx)
			if capacity := translatorCapacity(); capacity > 0 && desired > capacity {
				desired = capacity
			}
			if desired > 0 {
				if started, stopped, err := ensureTranslatorInstances(desired); err != nil {
					log.Printf("translator reconciler: %v", err)
				} else if len(started) > 0 || len(stopped) > 0 {
					log.Printf("translator reconciler: arrancados=%v parados=%v", started, stopped)
				}
			}
			select {
			case <-ctx.Done():
				return
			case <-time.After(30 * time.Second):
			}
		}
	}()
}

func configuredTranslatorWorkers(ctx context.Context) int {
	var raw string
	if err := db.GetPool().QueryRow(ctx, "SELECT value FROM config WHERE key='translator_workers'").Scan(&raw); err != nil {
		return 1
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < 1 {
		return 1
	}
	if n > maxTranslatorWorkers {
		return maxTranslatorWorkers
	}
	return n
}

func collectTranslatorLive(ctx context.Context) translatorLiveResponse {
	out := translatorLiveResponse{
		Mode:       "native",
		PackReady:  packReady(),
		Configured: configuredTranslatorWorkers(ctx),
		Capacity:   translatorCapacity(),
		Instances:  translatorInstances(),
	}

	var pending, done, failed int64
	_ = db.GetPool().QueryRow(ctx, `SELECT
		(SELECT COUNT(*) FROM traducciones WHERE status='pending'),
		(SELECT COUNT(*) FROM traducciones WHERE status='done'),
		(SELECT COUNT(*) FROM traducciones WHERE status='error')`).Scan(&pending, &done, &failed)
	out.Queue, out.Done, out.Error = pending, done, failed

	// Actividad por worker. La ventana de filas es amplia (20 min) para que un
	// worker que está con un lote largo no desaparezca del panel; los ritmos se
	// calculan igualmente sobre 5 y 10 minutos.
	rows, err := db.GetPool().Query(ctx, `
		SELECT COALESCE(NULLIF(hostname, ''), 'worker'),
		       COALESCE(SUM(items_translated) FILTER (WHERE created_at >= NOW() - INTERVAL '5 minutes'), 0),
		       COALESCE(SUM(items_translated) FILTER (WHERE created_at >= NOW() - INTERVAL '10 minutes'), 0),
		       COALESCE(SUM(elapsed_ms) FILTER (WHERE created_at >= NOW() - INTERVAL '10 minutes'), 0),
		       EXTRACT(EPOCH FROM (clock_timestamp() - MAX(created_at)))::bigint
		FROM translation_stats
		WHERE created_at >= NOW() - INTERVAL '20 minutes'
		GROUP BY 1
		ORDER BY 2 DESC`)
	if err == nil {
		defer rows.Close()
		var totalRate float64
		for rows.Next() {
			var w translatorWorkerStat
			var elapsedMs, ageS int64
			if err := rows.Scan(&w.ID, &w.Items5m, &w.Items10m, &elapsedMs, &ageS); err != nil {
				break
			}
			w.LastSeenS = ageS
			if elapsedMs > 0 {
				w.RatePerMin = round1(float64(w.Items10m) / (float64(elapsedMs) / 60000.0))
			}
			// Un worker que lleva 15 min sin cerrar un lote está parado, colgado
			// o con un artículo enorme. Por debajo de eso está trabajando aunque
			// no haya terminado el lote (con lotes de 24 noticias reporta cada
			// ~1 minuto).
			switch {
			case ageS > 900:
				w.State = "stalled"
			case w.Items5m > 0:
				w.State = "running"
			default:
				w.State = "idle"
			}
			out.Workers = append(out.Workers, w)
			out.Last5Min += w.Items5m
			totalRate += w.RatePerMin
		}
		// El ritmo global es la SUMA de los ritmos de cada traductor. Antes se
		// calculaba pooled (items/tiempo total), que da un valor menor que la
		// suma cuando varios workers trabajan en paralelo y no cuadraba con la
		// tabla por worker.
		out.RatePerMin = round1(totalRate)
	} else {
		log.Printf("workers live: %v", err)
	}
	if out.Workers == nil {
		out.Workers = []translatorWorkerStat{}
	}

	if out.Instances == nil {
		out.Instances = []translatorInstance{}
	}
	sort.SliceStable(out.Instances, func(i, j int) bool {
		a, errA := strconv.Atoi(out.Instances[i].ID)
		b, errB := strconv.Atoi(out.Instances[j].ID)
		if errA == nil && errB == nil {
			return a < b
		}
		return out.Instances[i].ID < out.Instances[j].ID
	})
	return out
}

func round1(f float64) float64 {
	return float64(int(f*10+0.5)) / 10
}

// translatorAggregate devuelve las noticias traducidas y el ritmo/minuto
// agregado de todos los traductores. El ritmo es la SUMA de los ritmos por
// host (no items/tiempo pooled), para que coincida con la tabla del panel.
func translatorAggregate(ctx context.Context, window string) (int64, float64) {
	var items int64
	var rate float64
	_ = db.GetPool().QueryRow(ctx, `
		SELECT COALESCE(SUM(items), 0), COALESCE(SUM(rate), 0)
		FROM (
			SELECT SUM(items_translated) AS items,
			       CASE WHEN SUM(elapsed_ms) > 0
			            THEN SUM(items_translated)::float / (SUM(elapsed_ms) / 60000.0)
			            ELSE 0 END AS rate
			FROM translation_stats
			WHERE created_at >= NOW() - $1::interval
			GROUP BY hostname
		) s
	`, window).Scan(&items, &rate)
	return items, rate
}
