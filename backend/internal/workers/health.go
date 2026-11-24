// RSS2 — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package workers

import (
	"net/http"

	"github.com/rss2/backend/internal/logger"
)

// StartHealthServer arranca el servidor /health de un worker en segundo plano.
//
// En Docker cada worker vive en su propio contenedor y usa :8080. En la
// instalacion Windows varios workers comparten host, asi que el instalador les
// asigna un WORKER_HEALTH_PORT distinto; con "0" el servidor no se abre. La
// interfaz la fija SERVER_HOST (vacio en Docker), de modo que en Windows queda
// en 127.0.0.1 y no se publica en la LAN.
func StartHealthServer() {
	if !HealthEnabled() {
		logger.Info().Msg("Health check server disabled (WORKER_HEALTH_PORT=0)")
		return
	}

	addr := HealthAddr()
	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		if err := HealthCheck(r.Context()); err != nil {
			http.Error(w, "unhealthy", http.StatusServiceUnavailable)
			return
		}
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})

	logger.Info().Msg("Health check server listening on " + addr)
	go func() {
		if err := http.ListenAndServe(addr, mux); err != nil {
			logger.Error().Err(err).Msg("Health check server error")
		}
	}()
}
