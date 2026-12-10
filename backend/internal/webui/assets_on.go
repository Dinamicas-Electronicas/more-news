// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

//go:build webui

package webui

import (
	"embed"
	"io/fs"
)

// dist/ se genera con `make webui` (copia de frontend/dist) antes de compilar
// con -tags webui. No se versiona.
//
//go:embed all:dist
var embedded embed.FS

func init() {
	if sub, err := fs.Sub(embedded, "dist"); err == nil {
		assets = sub
	}
}
