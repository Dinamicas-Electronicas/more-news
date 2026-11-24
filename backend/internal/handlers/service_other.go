//go:build !windows

// Stubs para que el backend siga compilando en Linux (Docker).
// SPDX-License-Identifier: MIT

package handlers

import "fmt"

func queryServiceState(name string) string { return "not_installed" }

func controlService(name, action string) (string, error) {
	return "", fmt.Errorf("el control de servicios solo está disponible en Windows")
}
