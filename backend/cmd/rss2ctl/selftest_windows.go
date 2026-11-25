//go:build windows

// Autoprueba del entorno Python/IA durante la instalación.
// SPDX-License-Identifier: MIT

package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// runPythonSelfTest comprueba que el Python embebido puede importar
// ctranslate2 con las DLL del runtime VC++ que van en ai\.
func runPythonSelfTest(python string) {
	if _, err := os.Stat(python); err != nil {
		return
	}
	cmd := hiddenCmd(python, "-c", "import ctranslate2; print('ctranslate2', ctranslate2.__version__)")
	cmd.Dir = filepath.Dir(python)
	done := make(chan struct{})
	var output []byte
	var runErr error
	go func() {
		output, runErr = cmd.CombinedOutput()
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(90 * time.Second):
		if cmd.Process != nil {
			_ = cmd.Process.Kill()
		}
		fmt.Println("aviso: la autoprueba de Python/ctranslate2 agotó el tiempo")
		return
	}
	if runErr != nil {
		fmt.Printf("aviso: no se pudo importar ctranslate2: %v: %s\n",
			runErr, strings.TrimSpace(string(output)))
		return
	}
	fmt.Printf("python/ctranslate2 OK: %s\n", strings.TrimSpace(string(output)))
}
