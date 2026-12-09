//go:build !windows

// Control de los servicios de RSS2 en la edición Linux.
//
// Sustituye al stub que el repositorio usa en Docker: la edición nativa
// registra unidades systemd rss2-* y el panel System debe poder consultarlas,
// arrancarlas, pararlas y reiniciarlas, igual que en Windows con el SCM.
//
// El API corre como el usuario rss2; /etc/polkit-1/rules.d/49-rss2.rules le
// permite gestionar solo sus propias unidades sin pedir contraseña.
//
// SPDX-License-Identifier: MIT
package handlers

import (
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

// linuxUnits traduce los nombres internos (los mismos que usa Windows) a las
// unidades systemd del paquete.
var linuxUnits = map[string]string{
	"RSS2Postgres":        "rss2-postgres",
	"RSS2Server":          "rss2-server",
	"RSS2Ingestor":        "rss2-ingestor",
	"RSS2Scraper":         "rss2-scraper",
	"RSS2Discovery":       "rss2-discovery",
	"RSS2Topics":          "rss2-topics",
	"RSS2Wiki":            "rss2-wiki",
	"RSS2EventClustering": "rss2-event-clustering",
	"RSS2Langdetect":      "rss2-langdetect",
	"RSS2NER":             "rss2-ner",
	"RSS2Embeddings":      "rss2-embeddings",
	"RSS2Translator":      "rss2-translator",
	"RSS2TTS":             "rss2-tts",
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
	// /run/systemd/system solo existe cuando systemd es el init real (no en
	// contenedores sin systemd).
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
