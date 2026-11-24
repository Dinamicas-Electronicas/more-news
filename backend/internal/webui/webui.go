// RSS2 — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

// Package webui sirve la SPA compilada desde el propio binario.
//
// En Docker la sirve nginx; en la instalacion Windows todo-en-uno no hay nginx,
// asi que el mismo server.exe sirve el frontend. La SPA se embebe solo cuando
// se compila con -tags webui (y dist/ existe); sin el tag, este paquete no hace
// nada y el binario sigue funcionando detras de nginx.
package webui

import (
	"io/fs"
	"net/http"
	"strings"

	"github.com/gin-gonic/gin"
)

// assets es el sistema de ficheros embebido (lo rellena assets_on.go).
var assets fs.FS

// Enabled indica si el binario lleva la SPA dentro.
func Enabled() bool { return assets != nil }

// Register monta la SPA para todo lo que no sea API, WebSocket, health o
// Swagger. Las rutas desconocidas de la SPA devuelven index.html (history
// mode de React Router).
func Register(r *gin.Engine) {
	if assets == nil {
		return
	}

	fileServer := http.FileServer(http.FS(assets))

	r.NoRoute(func(c *gin.Context) {
		request := c.Request
		name := strings.TrimPrefix(request.URL.Path, "/")
		prefix, _, _ := strings.Cut(name, "/")

		switch prefix {
		case "api", "ws", "health", "swagger":
			c.JSON(http.StatusNotFound, gin.H{"error": "not found"})
			return
		}
		if request.Method != http.MethodGet && request.Method != http.MethodHead {
			return
		}
		if st, err := fs.Stat(assets, name); err == nil && st.Mode().IsRegular() && name != "index.html" {
			if prefix == "assets" {
				c.Header("Cache-Control", "public, max-age=31536000, immutable")
			}
			c.Status(http.StatusOK)
			fileServer.ServeHTTP(c.Writer, request)
			return
		}
		if prefix == "assets" || (name != "" && name != "index.html" && !strings.Contains(request.Header.Get("Accept"), "text/html")) {
			return
		}

		// Fallback SPA: /news/123 lo resuelve React Router.
		c.Header("Cache-Control", "no-store")
		c.Status(http.StatusOK)
		http.ServeFileFS(c.Writer, request, assets, "index.html")
	})
}
