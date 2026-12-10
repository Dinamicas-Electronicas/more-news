//go:build windows

// Consulta y control de servicios de Windows con permisos mínimos.
// mgr.Connect() pide SC_MANAGER_ALL_ACCESS, que NetworkService no tiene.
// SPDX-License-Identifier: MIT

package handlers

import (
	"fmt"
	"os"
	"path/filepath"
	"time"

	"golang.org/x/sys/windows"
)

func openSCM() (windows.Handle, error) {
	return windows.OpenSCManager(nil, nil,
		windows.SC_MANAGER_CONNECT|windows.SC_MANAGER_ENUMERATE_SERVICE)
}

func openService(scm windows.Handle, name string, access uint32) (windows.Handle, error) {
	p, err := windows.UTF16PtrFromString(name)
	if err != nil {
		return 0, err
	}
	return windows.OpenService(scm, p, access)
}

func queryServiceState(name string) string {
	scm, err := openSCM()
	if err != nil {
		return "unknown"
	}
	defer windows.CloseServiceHandle(scm)
	h, err := openService(scm, name, windows.SERVICE_QUERY_STATUS)
	if err != nil {
		if err == windows.ERROR_SERVICE_DOES_NOT_EXIST {
			return "not_installed"
		}
		return "unknown"
	}
	defer windows.CloseServiceHandle(h)
	var st windows.SERVICE_STATUS
	if err := windows.QueryServiceStatus(h, &st); err != nil {
		return "unknown"
	}
	switch st.CurrentState {
	case windows.SERVICE_STOPPED:
		return "stopped"
	case windows.SERVICE_START_PENDING:
		return "starting"
	case windows.SERVICE_STOP_PENDING:
		return "stopping"
	case windows.SERVICE_RUNNING:
		return "running"
	case windows.SERVICE_CONTINUE_PENDING:
		return "continuing"
	case windows.SERVICE_PAUSE_PENDING:
		return "pausing"
	case windows.SERVICE_PAUSED:
		return "paused"
	}
	return "unknown"
}

func controlService(name, action string) (string, error) {
	scm, err := openSCM()
	if err != nil {
		return "", fmt.Errorf("no se pudo abrir el SCM: %w", err)
	}
	defer windows.CloseServiceHandle(scm)

	const access = windows.SERVICE_START | windows.SERVICE_STOP |
		windows.SERVICE_QUERY_STATUS | windows.SERVICE_INTERROGATE
	h, err := openService(scm, name, access)
	if err != nil {
		return "", fmt.Errorf("no se pudo abrir %s: %w", name, err)
	}
	defer windows.CloseServiceHandle(h)

	waitFor := func(want string) error {
		deadline := time.Now().Add(45 * time.Second)
		for time.Now().Before(deadline) {
			if queryServiceState(name) == want {
				return nil
			}
			time.Sleep(500 * time.Millisecond)
		}
		return fmt.Errorf("tiempo agotado esperando %s (estado %s)", want, queryServiceState(name))
	}

	start := func() error {
		if err := windows.StartService(h, 0, nil); err != nil &&
			err != windows.ERROR_SERVICE_ALREADY_RUNNING {
			return err
		}
		return waitFor("running")
	}
	stop := func() error {
		var st windows.SERVICE_STATUS
		if err := windows.ControlService(h, windows.SERVICE_CONTROL_STOP, &st); err != nil &&
			err != windows.ERROR_SERVICE_NOT_ACTIVE {
			return err
		}
		return waitFor("stopped")
	}

	switch action {
	case "start":
		if err := start(); err != nil {
			return queryServiceState(name), err
		}
		return "running", nil
	case "stop":
		if err := stop(); err != nil {
			return queryServiceState(name), err
		}
		return "stopped", nil
	case "restart":
		if err := stop(); err != nil {
			return queryServiceState(name), err
		}
		if err := start(); err != nil {
			return queryServiceState(name), err
		}
		return "running", nil
	}
	return queryServiceState(name), fmt.Errorf("acción no válida: %s", action)
}

// translatorInstances: en Windows el traductor es un único servicio; el número
// de "workers" son hilos de CTranslate2 dentro de ese proceso.
func translatorInstances() []translatorInstance {
	st := queryServiceState("MoreNewsTranslator")
	if st == "not_installed" {
		return nil
	}
	return []translatorInstance{{ID: "MoreNewsTranslator", State: st}}
}

// ensureTranslatorInstances no puede crear procesos nuevos en Windows: el
// servicio es único y los hilos se ajustan con CT2_INTER_THREADS.
func ensureTranslatorInstances(n int) ([]string, []string, error) {
	if n != 1 {
		return nil, nil, fmt.Errorf("en Windows el traductor es un único servicio; ajusta los hilos (workers) en la configuración")
	}
	if queryServiceState("MoreNewsTranslator") == "running" {
		return nil, nil, nil
	}
	if _, err := controlService("MoreNewsTranslator", "start"); err != nil {
		return nil, nil, err
	}
	return []string{"MoreNewsTranslator"}, nil, nil
}

// packReady comprueba que el pack de IA con NLLB está instalado.
func stopTranslatorInstances() error {
	if queryServiceState("MoreNewsTranslator") == "not_installed" {
		return nil
	}
	_, err := controlService("MoreNewsTranslator", "stop")
	return err
}

func packReady() bool {
	base := os.Getenv("ProgramData")
	if base == "" {
		return false
	}
	_, err := os.Stat(filepath.Join(base, "MoreNews", "ai", "models", "nllb-ct2", "model.bin"))
	return err == nil
}

// translatorCapacity: en Windows solo hay un proceso de traducción.
func translatorCapacity() int { return 1 }
