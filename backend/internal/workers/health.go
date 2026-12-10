// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package workers

import (
	"net/http"

	"github.com/Dinamicas-Electronicas/more-news/backend/internal/logger"
)

// StartHealthServer arranca el servidor /health de un worker en segundo plano.
//
// Cada worker es un proceso independiente en el mismo host, asi que el
// instalador le asigna un WORKER_HEALTH_PORT distinto; sin puerto (o con "0")
// el servidor no se abre. La interfaz la fija SERVER_HOST (127.0.0.1 por
// defecto) para no publicar los puertos de salud en la LAN.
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
