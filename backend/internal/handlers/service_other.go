//go:build !windows

// Control de los servicios de More News en la edición Linux.
//
// La edición nativa registra unidades systemd more-news-* y el panel System debe
// poder consultarlas, arrancarlas, pararlas y reiniciarlas, igual que en
// Windows con el SCM.
//
// El API corre como el usuario morenews; /etc/polkit-1/rules.d/49-more-news.rules le
// permite gestionar solo sus propias unidades sin pedir contraseña.
//
// SPDX-License-Identifier: MIT
package handlers

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// linuxUnits traduce los nombres internos (los mismos que usa Windows) a las
// unidades systemd del paquete.
var linuxUnits = map[string]string{
	"MoreNewsPostgres":        "more-news-postgres",
	"MoreNewsServer":          "more-news-server",
	"MoreNewsIngestor":        "more-news-ingestor",
	"MoreNewsScraper":         "more-news-scraper",
	"MoreNewsDiscovery":       "more-news-discovery",
	"MoreNewsTopics":          "more-news-topics",
	"MoreNewsWiki":            "more-news-wiki",
	"MoreNewsEventClustering": "more-news-event-clustering",
	"MoreNewsLangdetect":      "more-news-langdetect",
	"MoreNewsNER":             "more-news-ner",
	"MoreNewsEmbeddings":      "more-news-embeddings",
	"MoreNewsTranslator":      "more-news-translator",
	"MoreNewsTTS":             "more-news-tts",
}

func linuxUnit(name string) string {
	if unit, ok := linuxUnits[name]; ok {
		return unit
	}
	return strings.ToLower(name)
}

func systemdAvailable() bool {
	if _, err := exec.LookPath("systemctl"); err != nil {
		return false
	}
	// /run/systemd/system solo existe cuando systemd es el init real.
	ok, _ := filepath.Glob("/run/systemd/system")
	return len(ok) > 0
}

func queryServiceState(name string) string {
	if !systemdAvailable() {
		return "unknown"
	}
	unit := linuxUnit(name)
	load, err := exec.Command("systemctl", "show", "-p", "LoadState", "--value", unit).Output()
	if err != nil {
		return "not_installed"
	}
	switch strings.TrimSpace(string(load)) {
	case "not-found", "masked":
		return "not_installed"
	}
	out, err := exec.Command("systemctl", "show", "-p", "ActiveState", "--value", unit).Output()
	if err != nil {
		return "unknown"
	}
	switch strings.TrimSpace(string(out)) {
	case "active":
		return "running"
	case "activating":
		return "starting"
	case "deactivating":
		return "stopping"
	case "inactive", "failed":
		return "stopped"
	}
	return "unknown"
}

func controlService(name, action string) (string, error) {
	if !systemdAvailable() {
		return "", fmt.Errorf("systemd no está disponible en este entorno")
	}
	switch action {
	case "start", "stop", "restart":
	default:
		return queryServiceState(name), fmt.Errorf("acción no válida: %s", action)
	}
	unit := linuxUnit(name)
	out, err := exec.Command("systemctl", action, unit).CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg == "" {
			msg = err.Error()
		}
		return queryServiceState(name), fmt.Errorf("systemctl %s %s: %s", action, unit, msg)
	}
	want := "running"
	if action == "stop" {
		want = "stopped"
	}
	deadline := time.Now().Add(45 * time.Second)
	for time.Now().Before(deadline) {
		if queryServiceState(name) == want {
			return want, nil
		}
		time.Sleep(500 * time.Millisecond)
	}
	return queryServiceState(name), fmt.Errorf("tiempo agotado esperando %s (estado %s)", want, queryServiceState(name))
}

// ---------------------------------------------------------------------------
// Escalado del traductor
// ---------------------------------------------------------------------------
//
// La edición Linux trae una unidad por worker:
//
//	more-news-translator.service     → worker 1 (TRANSLATOR_ID=1)
//	more-news-translator@N.service   → workers 2..N (TRANSLATOR_ID=N)
//
// El número deseado vive en config.translator_workers y el servidor lo
// reconcilia cada 30 s (StartTranslatorReconciler): así el ajuste sobrevive a
// reinicios sin necesidad de `systemctl enable` por instancia (polkit solo
// autoriza org.freedesktop.systemd1.manage-units, no manage-unit-files).

const translatorBaseUnit = "more-news-translator"
const translatorTemplateUnit = "more-news-translator@"

func translatorInstanceUnit(i int) string {
	if i <= 1 {
		return translatorBaseUnit
	}
	return fmt.Sprintf("%s%d", translatorTemplateUnit, i)
}

func translatorInstances() []translatorInstance {
	if !systemdAvailable() {
		return nil
	}
	out, err := exec.Command("systemctl", "list-units", "--type=service", "--all",
		"--no-legend", "--plain", translatorBaseUnit+"*").Output()
	if err != nil {
		return nil
	}
	var instances []translatorInstance
	for _, line := range strings.Split(strings.TrimSpace(string(out)), "\n") {
		fields := strings.Fields(line)
		if len(fields) < 3 {
			continue
		}
		unit := fields[0]
		if !strings.HasSuffix(unit, ".service") || unit == translatorTemplateUnit+".service" {
			continue
		}
		if unit != translatorBaseUnit+".service" && !strings.HasPrefix(unit, translatorTemplateUnit) {
			continue
		}
		instances = append(instances, translatorInstance{
			ID:    strconv.Itoa(instanceNumber(strings.TrimSuffix(strings.TrimPrefix(unit, translatorBaseUnit), ".service"))),
			State: systemdActiveToState(fields[2]),
		})
	}
	return instances
}

func systemdActiveToState(active string) string {
	switch active {
	case "active":
		return "running"
	case "activating":
		return "starting"
	case "deactivating":
		return "stopping"
	case "failed":
		return "failed"
	}
	return "stopped"
}

// ensureTranslatorInstances arranca las instancias que faltan y para las que
// sobran. Es idempotente y seguro de llamar en bucle.
func ensureTranslatorInstances(n int) ([]string, []string, error) {
	if !systemdAvailable() {
		return nil, nil, fmt.Errorf("systemd no está disponible en este entorno")
	}
	if n < 1 {
		n = 1
	}

	running := map[int]bool{}
	for _, inst := range translatorInstances() {
		running[instanceNumber(inst.ID)] = inst.State == "running" || inst.State == "starting"
	}
	if !running[1] {
		running[1] = queryServiceState("MoreNewsTranslator") == "running"
	}

	var started, stopped []string
	for i := 1; i <= n; i++ {
		if running[i] {
			continue
		}
		unit := translatorInstanceUnit(i)
		if out, err := exec.Command("systemctl", "start", unit).CombinedOutput(); err != nil {
			msg := strings.TrimSpace(string(out))
			if msg == "" {
				msg = err.Error()
			}
			return started, stopped, fmt.Errorf("systemctl start %s: %s", unit, msg)
		}
		started = append(started, translatorInstanceUnit(i))
	}
	for i := n + 1; i <= maxTranslatorWorkers; i++ {
		if !running[i] {
			continue
		}
		unit := translatorInstanceUnit(i)
		if out, err := exec.Command("systemctl", "stop", unit).CombinedOutput(); err != nil {
			msg := strings.TrimSpace(string(out))
			if msg == "" {
				msg = err.Error()
			}
			return started, stopped, fmt.Errorf("systemctl stop %s: %s", unit, msg)
		}
		stopped = append(stopped, unit)
	}

	// systemd da el start por bueno aunque la unidad se salte por
	// ConditionPathExists: si no hay pack de IA no hay nada que escalar y hay
	// que decirlo en vez de fingir que hay N workers.
	if len(started) > 0 && !packReady() {
		return started, stopped, fmt.Errorf("el pack de IA no está instalado (sudo more-newsctl ai install)")
	}
	return started, stopped, nil
}

// stopTranslatorInstances detiene todas las instancias del traductor.
func stopTranslatorInstances() error {
	if !systemdAvailable() {
		return fmt.Errorf("systemd no está disponible en este entorno")
	}
	instances := translatorInstances()
	if len(instances) == 0 {
		// Al menos se intenta parar la unidad base.
		instances = []translatorInstance{{ID: "1", State: "unknown"}}
	}
	for _, inst := range instances {
		unit := translatorInstanceUnit(instanceNumber(inst.ID))
		out, err := exec.Command("systemctl", "stop", unit).CombinedOutput()
		if err != nil {
			msg := strings.TrimSpace(string(out))
			if msg == "" {
				msg = err.Error()
			}
			return fmt.Errorf("systemctl stop %s: %s", unit, msg)
		}
	}
	return nil
}

// instanceNumber traduce el ID de una instancia ("", "@3") a su número.
func instanceNumber(id string) int {
	id = strings.TrimPrefix(id, "@")
	if id == "" {
		return 1
	}
	n := 0
	for _, r := range id {
		if r < '0' || r > '9' {
			return 0
		}
		n = n*10 + int(r-'0')
	}
	return n
}

// packReady comprueba que el pack de IA con NLLB está instalado: sin él la
// unidad del traductor se salta por ConditionPathExists.
func packReady() bool {
	base := strings.TrimSpace(os.Getenv("MORENEWS_DATA_DIR"))
	if base == "" {
		base = "/var/lib/more-news"
	}
	if _, err := os.Stat(filepath.Join(base, "ai", "venv", "bin", "python")); err != nil {
		return false
	}
	_, err := os.Stat(filepath.Join(base, "ai", "models", "nllb-ct2", "model.bin"))
	return err == nil
}

// translatorCapacity estima cuántas instancias del traductor caben en la RAM
// del equipo. Cada una reserva ~1,9 GB de pico (modelo + KV cache con
// MAX_SEQ_PER_CALL=8); se dejan 2 GB de margen para PostgreSQL, el API y el
// resto del sistema. MemAvailable ya descuenta lo que ocupan las instancias
// que están corriendo, por eso se suman.
func translatorCapacity() int {
	availKB := memAvailableKB()
	if availKB <= 0 {
		return 0
	}
	running := 0
	for _, inst := range translatorInstances() {
		if inst.State == "running" {
			running++
		}
	}
	const perWorkerMB = 1900
	const reserveMB = 2048
	headroomMB := availKB/1024 - reserveMB
	if headroomMB < 0 {
		headroomMB = 0
	}
	n := running + headroomMB/perWorkerMB
	if n < 1 {
		n = 1
	}
	if n > maxTranslatorWorkers {
		n = maxTranslatorWorkers
	}
	return n
}

func memAvailableKB() int {
	data, err := os.ReadFile("/proc/meminfo")
	if err != nil {
		return 0
	}
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(line, "MemAvailable:") {
			continue
		}
		fields := strings.Fields(line)
		if len(fields) < 2 {
			return 0
		}
		kb, err := strconv.Atoi(fields[1])
		if err != nil {
			return 0
		}
		return kb
	}
	return 0
}
