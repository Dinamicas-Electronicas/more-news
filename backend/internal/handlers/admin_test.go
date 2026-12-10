// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package handlers

import (
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

// La instalacion Windows trae pg_dump/psql en <app>\pgsql\bin y no en PATH:
// pgBinary debe resolver PG_BIN_DIR antes de rendirse.
func TestPGBinaryUsesConfiguredDir(t *testing.T) {
	t.Setenv("SECRET_KEY", "test-secret")

	dir := t.TempDir()
	name := "pg_dump"
	if runtime.GOOS == "windows" {
		name += ".exe"
	}
	want := filepath.Join(dir, name)
	if err := os.WriteFile(want, []byte("stub"), 0o755); err != nil {
		t.Fatalf("no se pudo crear el stub: %v", err)
	}

	t.Setenv("PG_BIN_DIR", dir)

	if got := pgBinary("pg_dump"); got != want {
		t.Fatalf("pgBinary() = %q, esperado %q", got, want)
	}
}

// Sin PG_BIN_DIR ni la carpeta empaquetada, se cae a PATH (o al nombre).
func TestPGBinaryFallsBack(t *testing.T) {
	t.Setenv("SECRET_KEY", "test-secret")
	t.Setenv("PG_BIN_DIR", "")

	got := pgBinary("pg_dump_que_no_existe")
	if got != "pg_dump_que_no_existe" {
		t.Fatalf("pgBinary() = %q, esperado el nombre sin resolver", got)
	}
}
