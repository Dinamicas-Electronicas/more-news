// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package workers

import "testing"

func TestHealthAddrUsesInstallerPort(t *testing.T) {
	t.Setenv("WORKER_HEALTH_PORT", "18083")
	t.Setenv("SERVER_HOST", "127.0.0.1")
	if got := HealthAddr(); got != "127.0.0.1:18083" {
		t.Fatalf("HealthAddr = %q", got)
	}
}

func TestHealthAddrDefaultsToDisabled(t *testing.T) {
	t.Setenv("WORKER_HEALTH_PORT", "")
	t.Setenv("SERVER_HOST", "")
	// Sin puerto definido no se abre servidor: el defecto antiguo (:8080)
	// chocaba con el API en instalaciones nativas.
	if got := HealthAddr(); got != "" {
		t.Fatalf("HealthAddr = %q", got)
	}
	if HealthEnabled() {
		t.Fatal("sin WORKER_HEALTH_PORT el servidor debe estar desactivado")
	}
}

func TestHealthEnabled(t *testing.T) {
	t.Setenv("WORKER_HEALTH_PORT", "0")
	if HealthEnabled() {
		t.Fatal("WORKER_HEALTH_PORT=0 debe desactivar el servidor")
	}
	t.Setenv("WORKER_HEALTH_PORT", "18081")
	if !HealthEnabled() {
		t.Fatal("un puerto valido debe activar el servidor")
	}
}
