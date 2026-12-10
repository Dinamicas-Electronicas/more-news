//go:build webui

package webui

import (
	"io/fs"
	"strings"
	"testing"
)

// Con -tags webui el binario debe llevar dentro la SPA real (no un placeholder).
// Es la unica prueba que ejerce assets_on.go: build.ps1 copia frontend/dist a
// dist/ antes de compilar, y el workflow repite el mismo orden.
func TestEmbeddedDistIsUsable(t *testing.T) {
	if !Enabled() {
		t.Fatal("con -tags webui la SPA debe quedar embebida")
	}

	index, err := fs.ReadFile(assets, "index.html")
	if err != nil {
		t.Fatalf("falta index.html embebido: %v", err)
	}
	if !strings.Contains(string(index), `id="root"`) {
		t.Fatal("index.html no parece la SPA de More News")
	}

	entries, err := fs.ReadDir(assets, "assets")
	if err != nil || len(entries) == 0 {
		t.Fatalf("faltan los assets compilados: %v", err)
	}
	var hasJS, hasCSS bool
	for _, e := range entries {
		switch {
		case strings.HasSuffix(e.Name(), ".js"):
			hasJS = true
		case strings.HasSuffix(e.Name(), ".css"):
			hasCSS = true
		}
	}
	if !hasJS || !hasCSS {
		t.Fatalf("faltan el JS o el CSS de la SPA (js=%v css=%v)", hasJS, hasCSS)
	}
}
