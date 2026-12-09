// RSS2 — panel de sistema para la edición nativa de Windows.
// Expone estado de traducciones, hardware, GPU y control de los servicios.
// SPDX-License-Identifier: MIT

package handlers

import (
	"archive/zip"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/gin-gonic/gin"
	"github.com/rss2/backend/internal/config"
	"github.com/rss2/backend/internal/db"
)

type systemServiceDef struct {
	Name  string
	Label string
}

var systemServices = []systemServiceDef{
	{"RSS2Postgres", "PostgreSQL"},
	{"RSS2Server", "API + SPA"},
	{"RSS2Ingestor", "Ingestor RSS"},
	{"RSS2Scraper", "Scraper de contenido"},
	{"RSS2Discovery", "Descubrimiento de feeds"},
	{"RSS2Topics", "Clasificación por topics"},
	{"RSS2Wiki", "Resúmenes de Wikipedia"},
	{"RSS2EventClustering", "Agrupación de eventos"},
	{"RSS2Langdetect", "Detección de idioma"},
	{"RSS2NER", "Entidades (NER)"},
	{"RSS2Embeddings", "Embeddings"},
	{"RSS2Translator", "Traductor NLLB"},
	{"RSS2TTS", "Noticiario por voz"},
}

// Servicios que no se pueden parar desde el API sin dejar la aplicación sin
// interfaz o sin base de datos.
var systemProtectedServices = map[string]bool{
	"RSS2Server":   true,
	"RSS2Postgres": true,
}

type systemServiceInfo struct {
	Name         string `json:"name"`
	Label        string `json:"label"`
	Status       string `json:"status"`
	Controllable bool   `json:"controllable"`
}

type systemHardware struct {
	CPUCores    int   `json:"cpu_cores"`
	RAMTotalMB  int64 `json:"ram_total_mb"`
	RAMFreeMB   int64 `json:"ram_free_mb"`
	DiskTotalMB int64 `json:"disk_total_mb"`
	DiskFreeMB  int64 `json:"disk_free_mb"`
}

type systemGPU struct {
	Detected       bool   `json:"detected"`
	Name           string `json:"name"`
	Driver         string `json:"driver"`
	MemoryMB       int    `json:"memory_mb"`
	Compatible     bool   `json:"compatible"`
	Reason         string `json:"reason"`
	PackInstalled  bool   `json:"pack_installed"`
	PackVersion    string `json:"pack_version"`
	PackConfigured bool   `json:"pack_configured"`
	InstallHint    string `json:"install_hint"`
	PackStatus     string `json:"pack_status"`
	PackProgress   int    `json:"pack_progress"`
	PackError      string `json:"pack_error"`
}

type systemTranslations struct {
	Pending    int64   `json:"pending"`
	Done       int64   `json:"done"`
	Error      int64   `json:"error"`
	Last5Min   int64   `json:"last_5min"`
	RatePerMin float64 `json:"rate_per_min"`
}

type systemWorkers struct {
	Type    string `json:"type"`
	Workers int    `json:"workers"`
	Status  string `json:"status"`
	Mode    string `json:"mode"`
}

var hwCache struct {
	sync.Mutex
	at time.Time
	v  systemHardware
}

var gpuCache struct {
	sync.Mutex
	at time.Time
	v  systemGPU
}

var gpuPackState struct {
	sync.Mutex
	status   string
	progress int
	err      string
}

func serviceAction(name, action string) (string, error) {
	return controlService(name, action)
}

func getHardware() systemHardware {
	hwCache.Lock()
	defer hwCache.Unlock()
	if time.Since(hwCache.at) < 20*time.Second {
		return hwCache.v
	}
	h := systemHardware{CPUCores: runtime.NumCPU()}
	if runtime.GOOS == "windows" {
		script := `$os=Get-CimInstance Win32_OperatingSystem; ` +
			`$d=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"; ` +
			`"$($os.TotalVisibleMemorySize);$($os.FreePhysicalMemory);$($d.Size);$($d.FreeSpace)"`
		out, err := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-Command", script).Output()
		if err == nil {
			parts := strings.Split(strings.TrimSpace(strings.ReplaceAll(string(out), "\r", "")), ";")
			if len(parts) == 4 {
				total, _ := strconv.ParseInt(parts[0], 10, 64)
				free, _ := strconv.ParseInt(parts[1], 10, 64)
				dt, _ := strconv.ParseInt(parts[2], 10, 64)
				df, _ := strconv.ParseInt(parts[3], 10, 64)
				h.RAMTotalMB = total / 1024
				h.RAMFreeMB = free / 1024
				h.DiskTotalMB = dt / (1024 * 1024)
				h.DiskFreeMB = df / (1024 * 1024)
			}
		}
	}
	hwCache.v = h
	hwCache.at = time.Now()
	return h
}

func readGPUInfo() systemGPU {
	gpuCache.Lock()
	defer gpuCache.Unlock()
	if time.Since(gpuCache.at) < 30*time.Second {
		v := gpuCache.v
		v.PackStatus, v.PackProgress, v.PackError = packState()
		return v
	}

	g := systemGPU{Reason: "No se detecta una GPU NVIDIA"}
	if runtime.GOOS == "windows" {
		candidates := []string{
			"nvidia-smi",
			`C:\Windows\System32\nvidia-smi.exe`,
			`C:\Program Files\NVIDIA Corporation\NVSMI\nvidia-smi.exe`,
		}
		for _, exe := range candidates {
			out, err := exec.Command(exe, "--query-gpu=name,driver_version,memory.total",
				"--format=csv,noheader,nounits").Output()
			if err != nil || strings.TrimSpace(string(out)) == "" {
				continue
			}
			line := strings.Split(strings.ReplaceAll(strings.TrimSpace(string(out)), "\r", ""), "\n")[0]
			parts := strings.Split(line, ",")
			if len(parts) >= 3 {
				g.Detected = true
				g.Name = strings.TrimSpace(parts[0])
				g.Driver = strings.TrimSpace(parts[1])
				g.MemoryMB, _ = strconv.Atoi(strings.TrimSpace(parts[2]))
				major, _ := strconv.Atoi(strings.Split(g.Driver, ".")[0])
				g.Compatible = major >= 535 && g.MemoryMB >= 4096
				if !g.Compatible {
					g.Reason = fmt.Sprintf("Controlador %s o VRAM %d MB insuficientes (se recomienda 535+ y 6 GB)", g.Driver, g.MemoryMB)
				}
				break
			}
		}
		if !g.Detected {
			out, err := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
				`(Get-CimInstance Win32_VideoController | Select-Object -First 1 -ExpandProperty Name)`).Output()
			if err == nil && strings.TrimSpace(string(out)) != "" {
				g.Reason = "No se detecta NVIDIA; adaptador: " + strings.TrimSpace(string(out))
			}
		}
	} else if runtime.GOOS == "linux" {
		// Edición nativa Linux: basta con el driver (nvidia-smi); cuBLAS y
		// cuDNN los pone `rss2ctl ai install-nvidia` en el venv del pack.
		out, err := exec.Command("nvidia-smi", "--query-gpu=name,driver_version,memory.total",
			"--format=csv,noheader,nounits").Output()
		if err == nil && strings.TrimSpace(string(out)) != "" {
			line := strings.Split(strings.TrimSpace(string(out)), "\n")[0]
			parts := strings.Split(line, ",")
			if len(parts) >= 3 {
				g.Detected = true
				g.Name = strings.TrimSpace(parts[0])
				g.Driver = strings.TrimSpace(parts[1])
				g.MemoryMB, _ = strconv.Atoi(strings.TrimSpace(parts[2]))
				g.Compatible = g.MemoryMB >= 3000
				g.PackConfigured = true
				g.InstallHint = "sudo rss2ctl ai install-nvidia"
				g.PackInstalled = translatorGPUConfigured()
				if g.PackInstalled {
					g.PackVersion = "cuda"
					g.Reason = "Worker NVIDIA activo (device=cuda)"
				} else {
					g.Reason = "GPU detectada; el traductor sigue en CPU"
				}
			}
		}
	}

	marker := gpuPackMarkerPath()
	if data, err := os.ReadFile(marker); err == nil {
		var m struct {
			Version string `json:"version"`
		}
		if jsonUnmarshal(data, &m) == nil && m.Version != "" {
			g.PackInstalled = true
			g.PackVersion = m.Version
		}
	}
	g.PackConfigured = gpuPackURL() != ""
	gpuCache.v = g
	gpuCache.at = time.Now()
	g.PackStatus, g.PackProgress, g.PackError = packState()
	return g
}

// jsonUnmarshal evita arrastrar encoding/json solo para el marcador.
func jsonUnmarshal(data []byte, v any) error {
	return json.Unmarshal(data, v)
}

// translatorGPUConfigured indica si el traductor tiene el drop-in de systemd
// que lo pasa a CUDA (lo escribe `rss2ctl ai install-nvidia`).
func translatorGPUConfigured() bool {
	_, err := os.Stat("/etc/systemd/system/rss2-translator.service.d/nvidia.conf")
	return err == nil
}

func gpuRoot() string {
	base := os.Getenv("ProgramData")
	if base == "" {
		return ""
	}
	return filepath.Join(base, "RSS2", "gpu")
}

func gpuPackMarkerPath() string {
	root := gpuRoot()
	if root == "" {
		return ""
	}
	return filepath.Join(root, "pack.json")
}

func gpuPackURL() string {
	if v := strings.TrimSpace(os.Getenv("RSS2_GPU_PACK_URL")); v != "" {
		return v
	}
	var v string
	_ = db.GetPool().QueryRow(contextBackground(), "SELECT value FROM config WHERE key = 'gpu_pack_url'").Scan(&v)
	return strings.TrimSpace(v)
}

func contextBackground() context.Context { return context.Background() }

func packState() (string, int, string) {
	gpuPackState.Lock()
	defer gpuPackState.Unlock()
	if gpuPackState.status == "" {
		return "idle", 0, ""
	}
	return gpuPackState.status, gpuPackState.progress, gpuPackState.err
}

func GetSystemInfo(c *gin.Context) {
	ctx := c.Request.Context()

	var pending, done, failed, last5 int64
	var elapsed float64
	db.GetPool().QueryRow(ctx, `SELECT
		(SELECT COUNT(*) FROM traducciones WHERE status='pending'),
		(SELECT COUNT(*) FROM traducciones WHERE status='done'),
		(SELECT COUNT(*) FROM traducciones WHERE status='error')`).Scan(&pending, &done, &failed)
	db.GetPool().QueryRow(ctx, `SELECT COALESCE(SUM(items_translated),0), COALESCE(SUM(elapsed_ms),0)
		FROM translation_stats WHERE created_at >= NOW() - INTERVAL '5 minutes'`).Scan(&last5, &elapsed)

	rate := 0.0
	if elapsed > 0 {
		rate = float64(last5) / (elapsed / 60000.0)
	}

	var newsTotal, feedsTotal int64
	db.GetPool().QueryRow(ctx, `SELECT (SELECT COUNT(*) FROM noticias), (SELECT COUNT(*) FROM feeds WHERE activo=true)`).
		Scan(&newsTotal, &feedsTotal)

	var wType, wStatus, wWorkersRaw string
	_ = db.GetPool().QueryRow(ctx, "SELECT COALESCE((SELECT value FROM config WHERE key='translator_type'),'cpu')").Scan(&wType)
	_ = db.GetPool().QueryRow(ctx, "SELECT COALESCE((SELECT value FROM config WHERE key='translator_workers'),'2')").Scan(&wWorkersRaw)
	_ = db.GetPool().QueryRow(ctx, "SELECT COALESCE((SELECT value FROM config WHERE key='translator_status'),'stopped')").Scan(&wStatus)
	wWorkers, _ := strconv.Atoi(wWorkersRaw)
	if runtime.GOOS == "windows" {
		if queryServiceState("RSS2Translator") == "running" {
			wStatus = "running"
		} else {
			wStatus = "stopped"
		}
	}
	mode := "native"
	if runtime.GOOS != "windows" {
		mode = "docker"
	}

	services := make([]systemServiceInfo, 0, len(systemServices))
	for _, s := range systemServices {
		st := queryServiceState(s.Name)
		if st == "not_installed" {
			continue
		}
		services = append(services, systemServiceInfo{
			Name: s.Name, Label: s.Label, Status: st,
			Controllable: !systemProtectedServices[s.Name] && st != "unknown",
		})
	}

	c.JSON(http.StatusOK, gin.H{
		"translations": systemTranslations{
			Pending: pending, Done: done, Error: failed,
			Last5Min: last5, RatePerMin: float64(int(rate*10)) / 10,
		},
		"news":     gin.H{"total": newsTotal, "feeds": feedsTotal},
		"workers":  systemWorkers{Type: wType, Workers: wWorkers, Status: wStatus, Mode: mode},
		"system":   getHardware(),
		"services": services,
		"gpu":      readGPUInfo(),
	})
}

type serviceActionRequest struct {
	Name   string `json:"name"`
	Action string `json:"action"`
}

func PostSystemService(c *gin.Context) {
	var req serviceActionRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid request", "message": err.Error()})
		return
	}
	allowed := false
	for _, s := range systemServices {
		if s.Name == req.Name {
			allowed = true
			break
		}
	}
	if !allowed {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Servicio desconocido"})
		return
	}
	if systemProtectedServices[req.Name] {
		c.JSON(http.StatusBadRequest, gin.H{
			"error":   "protected_service",
			"message": "Este servicio no se puede parar desde la aplicación: dejaría el panel o la base de datos sin servicio.",
		})
		return
	}
	if req.Action != "start" && req.Action != "stop" && req.Action != "restart" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Acción no válida"})
		return
	}

	state, err := serviceAction(req.Name, req.Action)
	if err != nil {
		c.JSON(http.StatusInternalServerError, gin.H{"error": "No se pudo " + req.Action + " " + req.Name, "message": err.Error(), "status": state})
		return
	}
	c.JSON(http.StatusOK, gin.H{"name": req.Name, "action": req.Action, "status": state})
}

type workerConfigRequest struct {
	Type    string `json:"type"`
	Workers int    `json:"workers"`
}

func PostSystemWorkers(c *gin.Context) {
	var req workerConfigRequest
	if err := c.ShouldBindJSON(&req); err != nil {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid request", "message": err.Error()})
		return
	}
	if req.Type != "cpu" && req.Type != "gpu" {
		c.JSON(http.StatusBadRequest, gin.H{"error": "El tipo debe ser cpu o gpu"})
		return
	}
	if req.Workers < 1 || req.Workers > 8 {
		c.JSON(http.StatusBadRequest, gin.H{"error": "Los workers deben estar entre 1 y 8"})
		return
	}
	if req.Type == "gpu" {
		g := readGPUInfo()
		if !g.Detected || !g.Compatible {
			c.JSON(http.StatusBadRequest, gin.H{"error": "No hay una GPU NVIDIA compatible", "message": g.Reason})
			return
		}
	}

	setConfigValue("translator_type", req.Type)
	setConfigValue("translator_workers", strconv.Itoa(req.Workers))
	setConfigValue("translator_status", "running")

	warning := ""
	if runtime.GOOS == "windows" {
		compute := "int8"
		if req.Type == "gpu" {
			compute = "int8_float16"
		}
		env := map[string]string{
			"CT2_DEVICE":        req.Type,
			"CT2_COMPUTE_TYPE":  compute,
			"CT2_INTER_THREADS": strconv.Itoa(req.Workers),
		}
		if err := updateTranslatorEnv(env); err != nil {
			warning = "Configuración guardada, pero no se pudo editar el servicio: " + err.Error()
		} else if _, err := serviceAction("RSS2Translator", "stop"); err == nil {
			if _, err := serviceAction("RSS2Translator", "start"); err != nil {
				warning = "Configuración guardada, pero el traductor no arrancó: " + err.Error()
			}
		} else {
			warning = "Configuración guardada, pero no se pudo reiniciar el traductor: " + err.Error()
		}
	} else if !config.Get().DockerControl {
		// Edición nativa Linux: el tipo (CPU/GPU) se cambia con un drop-in de
		// systemd; aquí solo se puede ajustar el número de instancias.
		if _, _, err := ensureTranslatorInstances(req.Workers); err != nil {
			warning = "Se guardó el número de workers, pero no se pudo aplicar: " + err.Error()
		} else if req.Type == "gpu" {
			warning = "Para usar la GPU en Linux ejecuta: sudo rss2ctl ai install-nvidia"
		}
	}

	c.JSON(http.StatusOK, gin.H{
		"message": "Configuración de workers guardada",
		"type":    req.Type, "workers": req.Workers, "warning": warning,
	})
}

func setConfigValue(key, value string) {
	_, _ = db.GetPool().Exec(contextBackground(),
		"INSERT INTO config (key, value, updated_at) VALUES ($1,$2,NOW()) ON CONFLICT (key) DO UPDATE SET value=EXCLUDED.value, updated_at=NOW()", key, value)
}

// updateTranslatorEnv edita el XML de WinSW del traductor. Es idempotente: si
// la variable no existe la añade antes de </service>.
func updateTranslatorEnv(env map[string]string) error {
	base := os.Getenv("ProgramData")
	if base == "" {
		return fmt.Errorf("ProgramData no definido")
	}
	path := filepath.Join(base, "RSS2", "services", "RSS2Translator.xml")
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	xml := string(data)
	for k, v := range env {
		re := regexp.MustCompile(`<env\s+name="` + regexp.QuoteMeta(k) + `"\s+value="[^"]*"\s*/>`)
		line := fmt.Sprintf(`<env name="%s" value="%s"/>`, k, v)
		if re.MatchString(xml) {
			xml = re.ReplaceAllString(xml, line)
		} else {
			xml = strings.Replace(xml, "</service>", "  "+line+"\r\n</service>", 1)
		}
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(xml), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func PrepareGPUPack(c *gin.Context) {
	g := readGPUInfo()
	if !g.Detected || !g.Compatible {
		c.JSON(http.StatusBadRequest, gin.H{"error": "GPU no compatible", "message": g.Reason})
		return
	}
	url := gpuPackURL()
	if url == "" {
		c.JSON(http.StatusBadRequest, gin.H{
			"error":   "pack_no_configurado",
			"message": "Define RSS2_GPU_PACK_URL (o config.gpu_pack_url) con la URL del ZIP del pack CUDA/cuDNN.",
		})
		return
	}

	gpuPackState.Lock()
	if gpuPackState.status == "downloading" || gpuPackState.status == "installing" {
		gpuPackState.Unlock()
		c.JSON(http.StatusConflict, gin.H{"error": "Ya hay una descarga en curso"})
		return
	}
	gpuPackState.status = "downloading"
	gpuPackState.progress = 0
	gpuPackState.err = ""
	gpuPackState.Unlock()

	go downloadGPUPack(url)
	c.JSON(http.StatusAccepted, gin.H{"message": "Descarga del pack GPU iniciada"})
}

func downloadGPUPack(url string) {
	fail := func(err error) {
		gpuPackState.Lock()
		gpuPackState.status = "error"
		gpuPackState.err = err.Error()
		gpuPackState.Unlock()
	}
	root := gpuRoot()
	if root == "" {
		fail(fmt.Errorf("ProgramData no definido"))
		return
	}
	if err := os.MkdirAll(root, 0o755); err != nil {
		fail(err)
		return
	}
	zipPath := filepath.Join(root, "gpu-pack.zip")
	resp, err := http.Get(url)
	if err != nil {
		fail(err)
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		fail(fmt.Errorf("HTTP %d al descargar el pack", resp.StatusCode))
		return
	}
	out, err := os.Create(zipPath)
	if err != nil {
		fail(err)
		return
	}
	h := sha256.New()
	total := resp.ContentLength
	var written int64
	buf := make([]byte, 1<<20)
	for {
		n, rerr := resp.Body.Read(buf)
		if n > 0 {
			out.Write(buf[:n])
			h.Write(buf[:n])
			written += int64(n)
			if total > 0 {
				gpuPackState.Lock()
				gpuPackState.progress = int(written * 100 / total)
				gpuPackState.Unlock()
			}
		}
		if rerr == io.EOF {
			break
		}
		if rerr != nil {
			out.Close()
			fail(rerr)
			return
		}
	}
	out.Close()

	if want := strings.ToLower(strings.TrimSpace(os.Getenv("RSS2_GPU_PACK_SHA256"))); want != "" {
		got := hex.EncodeToString(h.Sum(nil))
		if got != want {
			os.Remove(zipPath)
			fail(fmt.Errorf("SHA-256 no coincide: esperado %s, obtenido %s", want, got))
			return
		}
	}

	gpuPackState.Lock()
	gpuPackState.status = "installing"
	gpuPackState.progress = 100
	gpuPackState.Unlock()

	dest := filepath.Join(root, "cuda")
	_ = os.RemoveAll(dest)
	if err := unzipSafe(zipPath, dest); err != nil {
		fail(err)
		return
	}
	version := time.Now().Format("20060102-150405")
	marker := gpuPackMarkerPath()
	_ = os.WriteFile(marker, []byte(fmt.Sprintf(`{"version":%q}`, version)), 0o644)

	env := map[string]string{
		"CT2_DEVICE":       "cuda",
		"CT2_COMPUTE_TYPE": "int8_float16",
		"CUDA_PATH":        dest,
		"GPU_PACK_DIR":     dest,
	}
	_ = updateTranslatorEnv(env)
	_, _ = serviceAction("RSS2Translator", "stop")
	_, _ = serviceAction("RSS2Translator", "start")

	gpuPackState.Lock()
	gpuPackState.status = "ready"
	gpuPackState.progress = 100
	gpuPackState.Unlock()
}

func unzipSafe(src, dest string) error {
	r, err := zip.OpenReader(src)
	if err != nil {
		return err
	}
	defer r.Close()
	destAbs, err := filepath.Abs(dest)
	if err != nil {
		return err
	}
	for _, f := range r.File {
		target := filepath.Join(destAbs, f.Name)
		if !strings.HasPrefix(target, destAbs+string(os.PathSeparator)) {
			return fmt.Errorf("ruta insegura en el ZIP: %s", f.Name)
		}
		if f.FileInfo().IsDir() {
			os.MkdirAll(target, 0o755)
			continue
		}
		os.MkdirAll(filepath.Dir(target), 0o755)
		rc, err := f.Open()
		if err != nil {
			return err
		}
		wc, err := os.Create(target)
		if err != nil {
			rc.Close()
			return err
		}
		_, err = io.Copy(wc, rc)
		rc.Close()
		wc.Close()
		if err != nil {
			return err
		}
	}
	return nil
}
