//go:build windows

package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

// Un payload puede llegar como junction junto al instalador. filepath.Walk no
// desciende en la raíz de un junction; copyTree debe hacerlo.
func TestCopyTreeFollowsJunctionRoot(t *testing.T) {
	base := t.TempDir()
	target := filepath.Join(base, "payload-real")
	if err := os.MkdirAll(filepath.Join(target, "bin"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(target, "database", "seed"), 0o755); err != nil {
		t.Fatal(err)
	}
	want := []byte("server")
	if err := os.WriteFile(filepath.Join(target, "bin", "server.exe"), want, 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(target, "database", "schema.sql"), []byte("--"), 0o644); err != nil {
		t.Fatal(err)
	}

	link := filepath.Join(base, "payload")
	if out, err := exec.Command("cmd.exe", "/c", "mklink", "/J", link, target).CombinedOutput(); err != nil {
		t.Skipf("no se pudo crear el junction: %v: %s", err, out)
	}

	dst := filepath.Join(base, "copia")
	if err := copyTree(link, dst); err != nil {
		t.Fatalf("copyTree: %v", err)
	}
	got, err := os.ReadFile(filepath.Join(dst, "bin", "server.exe"))
	if err != nil {
		t.Fatalf("falta bin/server.exe en la copia: %v", err)
	}
	if string(got) != string(want) {
		t.Fatalf("contenido = %q, quiero %q", got, want)
	}
	if _, err := os.Stat(filepath.Join(dst, "database", "schema.sql")); err != nil {
		t.Fatalf("falta database/schema.sql: %v", err)
	}
}
