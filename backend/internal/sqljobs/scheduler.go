// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

// Package sqljobs ejecuta funciones SQL programadas desde el backend.
//
// Es el "adaptador Go" de ADR-003: pg_cron no viene en la imagen
// pgvector/pgvector:pg16, asi que el tick vive en el proceso del backend y
// llama a la MISMA funcion SQL que usaria un cron. Es la pieza que permite
// retirar workers de coordinacion (F2) sin duplicar logica: el trabajo se
// define una vez, en SQL, y aqui solo se programa.
//
// Seguridad de ejecucion:
//   - cada trabajo se activa con una feature flag de app.feature_flags
//     (todas OFF por defecto), asi el codigo se despliega sin cambiar nada;
//   - cada trabajo tiene su propia goroutine e intervalo (la ruta rapida de
//     traducciones necesita ~30 s; un agregado como cooccurrences, una hora);
//   - se toma un advisory lock de sesion por trabajo, de modo que varias
//     replicas del backend no lo ejecutan a la vez;
//   - cada ejecucion tiene su propio timeout.
package sqljobs

import (
	"context"
	"errors"
	"fmt"
	"hash/fnv"
	"log"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Job describe un trabajo programado. El SQL debe ser una sentencia unica e
// idempotente: si se ejecuta dos veces el resultado es el mismo.
type Job struct {
	Flag        string // clave en app.feature_flags
	SQL         string // sentencia a ejecutar
	Args        []any  // parámetros de la sentencia
	Description string
	Interval    time.Duration // 0 = usar el intervalo global
}

// DefaultJobs es el catalogo de trabajos SQL. Anadir uno aqui no lo activa:
// hay que encender su flag.
//
// Las ventanas y lotes de traduccion se leen del entorno para no divergir de
// lo que tiene configurado el worker Python (SCHEDULER_*).
func DefaultJobs() []Job {
	lookback := envInt("SCHEDULER_LOOKBACK_MINUTES", 60)
	batch := envInt("SCHEDULER_BATCH", 2000)
	catchupHours := envInt("SCHEDULER_CATCHUP_LOOKBACK_HOURS", 168)
	catchupBatch := envInt("SCHEDULER_CATCHUP_BATCH", 20000)
	var targetLanguages []string
	for _, lang := range strings.Split(os.Getenv("TARGET_LANGS"), ",") {
		if lang = strings.TrimSpace(lang); lang != "" {
			targetLanguages = append(targetLanguages, lang)
		}
	}
	// Sin TARGET_LANGS se pasa NULL (no un array vacio): la funcion SQL cae
	// entonces en idiomas_disponibles. Un '{}' haria el bucle cero veces y el
	// scheduler dejaria de encolar en silencio.
	var translationArgs []any
	if len(targetLanguages) > 0 {
		translationArgs = []any{targetLanguages}
	} else {
		log.Printf("sqljobs: TARGET_LANGS esta vacio; se usan los idiomas activos de idiomas_disponibles")
		translationArgs = []any{nil}
	}

	return []Job{
		{
			Flag: "sql_translation_scheduler",
			SQL: fmt.Sprintf(
				"SELECT analytics.enqueue_translation_batch('created_at', interval '%d minutes', %d, $1::text[])",
				lookback, batch),
			Args:        translationArgs,
			Description: "traducciones: ruta rapida (created_at)",
			Interval:    30 * time.Second,
		},
		{
			Flag: "sql_translation_scheduler",
			SQL: fmt.Sprintf(
				"SELECT analytics.enqueue_translation_batch('updated_at', interval '%d hours', %d, $1::text[])",
				catchupHours, catchupBatch),
			Args:        translationArgs,
			Description: "traducciones: catch-up (updated_at)",
			Interval:    6 * time.Hour,
		},
		{
			Flag:        "sql_translation_scheduler",
			SQL:         "SELECT analytics.requeue_incomplete_translations($1::text[])",
			Args:        translationArgs,
			Description: "traducciones: requeue de done incompletas",
			Interval:    5 * time.Minute,
		},
		{
			Flag:        "sql_cooccurrences",
			SQL:         "SELECT analytics.refresh_entity_cooccurrences()",
			Description: "recalculo de entity_cooccurrences (F2.1)",
		},
		{
			Flag:        "sql_related",
			SQL:         "SELECT analytics.refresh_related_noticias()",
			Description: "top-k de noticias relacionadas (F2.2)",
		},
	}
}

// LockKey deriva un bigint estable y positivo del nombre del trabajo, para
// pg_try_advisory_lock. FNV-1a es determinista entre procesos y versiones.
func LockKey(name string) int64 {
	h := fnv.New64a()
	_, _ = h.Write([]byte(name))
	return int64(h.Sum64() & 0x7fffffffffffffff)
}

// ClampInterval evita intervalos absurdos. El minimo son 10 s: la ruta rapida
// de traducciones usa 30 s, pero un 0 o un negativo haria un bucle caliente.
func ClampInterval(d time.Duration) time.Duration {
	if d < 10*time.Second {
		return 10 * time.Second
	}
	return d
}

// EnabledFromRows convierte las claves activas en un mapa de busqueda.
func EnabledFromRows(keys []string) map[string]bool {
	out := make(map[string]bool, len(keys))
	for _, k := range keys {
		out[k] = true
	}
	return out
}

// StartDefault arranca el planificador cuando SQL_JOBS_ENABLED=true.
// SQL_JOBS_INTERVAL_MIN
// controla el periodo global (por defecto 60) y SQL_JOBS_TIMEOUT_MIN el
// timeout de cada trabajo (por defecto 30).
func StartDefault(pool *pgxpool.Pool) {
	if !envBool("SQL_JOBS_ENABLED", false) {
		return
	}
	interval := time.Duration(envInt("SQL_JOBS_INTERVAL_MIN", 60)) * time.Minute
	timeout := time.Duration(envInt("SQL_JOBS_TIMEOUT_MIN", 30)) * time.Minute
	Start(context.Background(), pool, interval, timeout, DefaultJobs())
}

// Start lanza una goroutine por trabajo, cada una con su intervalo.
func Start(ctx context.Context, pool *pgxpool.Pool, interval, timeout time.Duration, jobs []Job) {
	if timeout <= 0 {
		timeout = 30 * time.Minute
	}
	initialDelay := time.Duration(envInt("SQL_JOBS_INITIAL_DELAY_SEC", 120)) * time.Second
	if initialDelay < 0 {
		initialDelay = 0
	}

	for _, job := range jobs {
		iv := job.Interval
		if iv <= 0 {
			iv = interval
		}
		go loop(ctx, pool, ClampInterval(iv), timeout, initialDelay, job)
	}
}

func loop(ctx context.Context, pool *pgxpool.Pool, interval, timeout, initialDelay time.Duration, job Job) {
	// Deja que la base y los workers de arranque (NER, ingest) se estabilicen.
	select {
	case <-ctx.Done():
		return
	case <-time.After(initialDelay):
	}

	for {
		enabled, err := flagEnabled(ctx, pool, job.Flag)
		if err != nil {
			log.Printf("sqljobs[%s]: no se pudo leer la flag: %v", job.Flag, err)
		} else if enabled {
			runJob(ctx, pool, job, timeout)
		}

		select {
		case <-ctx.Done():
			return
		case <-time.After(interval):
		}
	}
}

// flagEnabled lee una flag concreta. Una base anterior a la migracion 72 no
// tiene la tabla: se trata como "desactivada", no como error.
func flagEnabled(ctx context.Context, pool *pgxpool.Pool, key string) (bool, error) {
	qctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()

	var enabled bool
	err := pool.QueryRow(qctx,
		`SELECT COALESCE((SELECT enabled FROM app.feature_flags WHERE key = $1), false)`,
		key).Scan(&enabled)
	if err != nil {
		if isMissingRelation(err) {
			return false, nil
		}
		return false, err
	}
	return enabled, nil
}

func runJob(parent context.Context, pool *pgxpool.Pool, job Job, timeout time.Duration) {
	// El advisory lock es de SESION: hay que tomarlo y soltarlo en la misma
	// conexion, por eso se adquiere una del pool y no se suelta hasta el final.
	conn, err := pool.Acquire(parent)
	if err != nil {
		log.Printf("sqljobs[%s]: sin conexion: %v", job.Flag, err)
		return
	}
	defer conn.Release()

	ctx, cancel := context.WithTimeout(parent, 15*time.Second)
	var locked bool
	err = conn.QueryRow(ctx, `SELECT pg_try_advisory_lock($1)`, LockKey(job.SQL)).Scan(&locked)
	cancel()
	if err != nil {
		log.Printf("sqljobs[%s]: advisory lock: %v", job.Flag, err)
		return
	}
	if !locked {
		log.Printf("sqljobs[%s]: ya lo esta ejecutando otra instancia, se omite", job.Flag)
		return
	}
	defer func() {
		uctx, ucancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer ucancel()
		_, _ = conn.Exec(uctx, `SELECT pg_advisory_unlock($1)`, LockKey(job.SQL))
	}()

	jobCtx, jobCancel := context.WithTimeout(parent, timeout)
	defer jobCancel()

	start := time.Now()
	if _, err := conn.Exec(jobCtx, job.SQL, job.Args...); err != nil {
		log.Printf("sqljobs[%s]: error tras %v: %v", job.Flag, time.Since(start).Round(time.Millisecond), err)
		return
	}
	log.Printf("sqljobs[%s]: %s completado en %v", job.Flag, job.Description, time.Since(start).Round(time.Millisecond))
}

func isMissingRelation(err error) bool {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "42P01", "3F000", "42883":
			return true
		}
	}
	return false
}

func envInt(key string, def int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil {
			return n
		}
	}
	return def
}

func envBool(key string, def bool) bool {
	if v := os.Getenv(key); v != "" {
		if b, err := strconv.ParseBool(v); err == nil {
			return b
		}
	}
	return def
}
