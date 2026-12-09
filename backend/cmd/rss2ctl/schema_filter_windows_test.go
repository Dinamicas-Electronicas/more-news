//go:build windows

// El psql portable de Windows puede ser anterior a PostgreSQL 16.4 y no
// entiende \restrict/\unrestrict. sqlWithoutRestrict debe quitarlas sin
// tocar el resto del dump.
// SPDX-License-Identifier: MIT
package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSQLWithoutRestrict(t *testing.T) {
	dir := t.TempDir()
	src := filepath.Join(dir, "schema.sql")
	content := "\\restrict abcDEF123\nCREATE TABLE t (i int);\n\\unrestrict abcDEF123\nINSERT INTO t VALUES (1);\n"
	if err := os.WriteFile(src, []byte(content), 0o600); err != nil {
		t.Fatal(err)
	}

	out, cleanup, err := sqlWithoutRestrict(src)
	if err != nil {
		t.Fatal(err)
	}
	defer cleanup()

	data, err := os.ReadFile(out)
	if err != nil {
		t.Fatal(err)
	}
	got := string(data)
	if strings.Contains(got, `\restrict`) || strings.Contains(got, `\unrestrict`) {
		t.Fatalf("quedaron meta-órdenes en el temporal: %q", got)
	}
	if !strings.Contains(got, "CREATE TABLE t") || !strings.Contains(got, "INSERT INTO t") {
		t.Fatalf("se perdió SQL del dump: %q", got)
	}

	// El original no se modifica.
	original, err := os.ReadFile(src)
	if err != nil {
		t.Fatal(err)
	}
	if string(original) != content {
		t.Fatal("el fichero original cambió")
	}
}
