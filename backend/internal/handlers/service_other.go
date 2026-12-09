//go:build !windows

// Stubs para que el backend siga compilando en Linux (Docker).
// La edición nativa (.deb) sustituye este fichero desde rss/overlay/.
// SPDX-License-Identifier: MIT

package handlers

import (
	"context"
	"fmt"
	"os/exec"
	"strings"
	"time"

	"github.com/rss2/backend/internal/config"
	"github.com/rss2/backend/internal/db"
)

func queryServiceState(name string) string { return "not_installed" }

func controlService(name, action string) (string, error) {
	return "", fmt.Errorf("el control de servicios solo está disponible en Windows")
}

// translatorInstances cuenta los contenedores del traductor en marcha.
func translatorInstances() []translatorInstance {
	cfg := config.Get()
	if !cfg.DockerControl {
		return nil
	}
	out, err := runCompose(cfg.DockerComposeDir, "ps", "-q", translatorComposeService())
	if err != nil {
		return nil
	}
	ids := strings.Fields(strings.TrimSpace(out))
	instances := make([]translatorInstance, 0, len(ids))
	for _, id := range ids {
		if len(id) > 12 {
			id = id[:12]
		}
		instances = append(instances, translatorInstance{ID: id, State: "running"})
	}
	return instances
}

// ensureTranslatorInstances escala el servicio de compose y devuelve qué se
// arrancó y qué se paró para poder enseñarlo en el panel.
func ensureTranslatorInstances(n int) ([]string, []string, error) {
	cfg := config.Get()
	if !cfg.DockerControl {
		return nil, nil, fmt.Errorf("el control de contenedores está desactivado (DOCKER_CONTROL_ENABLED=false)")
	}
	service := translatorComposeService()
	other := "translator"
	if service == "translator" {
		other = "translator-gpu"
	}

	before := map[string]bool{}
	for _, inst := range translatorInstances() {
		before[inst.ID] = true
	}

	// El servicio del otro tipo (CPU/GPU) no puede quedarse ocupando la cola.
	_, _ = runCompose(cfg.DockerComposeDir, "stop", other)
	if _, err := runCompose(cfg.DockerComposeDir, "up", "-d",
		"--scale", fmt.Sprintf("%s=%d", service, n), service); err != nil {
		return nil, nil, err
	}

	time.Sleep(1500 * time.Millisecond)
	after := translatorInstances()
	var started, stopped []string
	now := map[string]bool{}
	for _, inst := range after {
		now[inst.ID] = true
		if !before[inst.ID] {
			started = append(started, inst.ID)
		}
	}
	for id := range before {
		if !now[id] {
			stopped = append(stopped, id)
		}
	}
	return started, stopped, nil
}

func translatorComposeService() string {
	var kind string
	_ = db.GetPool().QueryRow(context.Background(),
		"SELECT value FROM config WHERE key='translator_type'").Scan(&kind)
	if strings.EqualFold(strings.TrimSpace(kind), "gpu") {
		return "translator-gpu"
	}
	return "translator"
}

// packReady indica si el modelo NLLB está disponible. En Docker siempre lo
// está: el modelo viaja en la imagen del traductor.
func packReady() bool { return true }

func runCompose(dir string, args ...string) (string, error) {
	cmd := exec.Command("docker", append([]string{"compose"}, args...)...)
	if dir != "" {
		cmd.Dir = dir
	}
	out, err := cmd.CombinedOutput()
	return string(out), err
}

// translatorCapacity devuelve cuántas instancias caben en la RAM del equipo.
// En Docker no se limita desde aquí (0 = sin límite conocido).
func translatorCapacity() int { return 0 }
