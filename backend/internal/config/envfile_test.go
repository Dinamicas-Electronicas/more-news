// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package config

import (
	"os"
	"path/filepath"
	"testing"
)

// envTestDir crea un directorio temporal junto al paquete. No se usa
// t.TempDir() porque otros tests de este paquete llaman os.Clearenv(): eso deja
// TEMP/TMP sin definir y t.TempDir() intentaria escribir en C:\WINDOWS.
func envTestDir(t *testing.T) string {
	t.Helper()
	dir, err := os.MkdirTemp(".", ".envfile-test-")
	if err != nil {
		t.Fatalf("no se pudo crear el directorio de prueba: %v", err)
	}
	t.Cleanup(func() { _ = os.RemoveAll(dir) })
	return dir
}

// La instalacion Windows lee la configuracion de more-news.env: finales de linea
// CRLF, rutas con barras invertidas y comentarios. No debe pisar lo que ya
// viene del entorno (WinSW pasa las variables al proceso del servicio).
func TestLoadEnvFile(t *testing.T) {
	dir := envTestDir(t)
	path := filepath.Join(dir, "more-news.env")
	content := "# comentario\r\n" +
		"SECRET_KEY=desde-el-fichero\r\n" +
		"MORENEWS_DATA_DIR=C:\\ProgramData\\MoreNews\r\n" +
		"QUOTED=\"C:\\Program Files\\MoreNews\"\r\n" +
		"LINEA_SIN_IGUAL\r\n" +
		"\r\n" +
		"VACIA=\r\n"
	if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}

	t.Setenv("MORENEWS_ENV_FILE", path)
	t.Setenv("SECRET_KEY", "desde-el-entorno")
	// Aseguramos que las claves que debe rellenar el fichero no esten puestas.
	clearEnv(t, "MORENEWS_DATA_DIR")
	clearEnv(t, "QUOTED")
	clearEnv(t, "VACIA")

	loadEnvFile()

	if got := os.Getenv("SECRET_KEY"); got != "desde-el-entorno" {
		t.Fatalf("el fichero no debe pisar el entorno: %q", got)
	}
	if got := os.Getenv("MORENEWS_DATA_DIR"); got != `C:\ProgramData\MoreNews` {
		t.Fatalf("MORENEWS_DATA_DIR = %q (se esperaba la ruta sin CR)", got)
	}
	if got := os.Getenv("QUOTED"); got != `C:\Program Files\MoreNews` {
		t.Fatalf("QUOTED = %q", got)
	}
	if v, ok := os.LookupEnv("VACIA"); !ok || v != "" {
		t.Fatalf("una clave vacia debe definirse como cadena vacia: %q (ok=%v)", v, ok)
	}
}

func TestLoadEnvFileMissingIsSilent(t *testing.T) {
	t.Setenv("MORENEWS_ENV_FILE", filepath.Join(envTestDir(t), "no-existe.env"))
	loadEnvFile() // no debe paniquear ni cambiar nada
}

func clearEnv(t *testing.T, key string) {
	t.Helper()
	old, had := os.LookupEnv(key)
	if err := os.Unsetenv(key); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if had {
			_ = os.Setenv(key, old)
		}
	})
}
