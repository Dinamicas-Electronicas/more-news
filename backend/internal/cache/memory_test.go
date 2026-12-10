// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package cache

import (
	"context"
	"testing"
	"time"
)

// El modo sin Redis (instalacion Windows) usa memory.go detras de la misma API.
func TestMemoryFallback(t *testing.T) {
	ctx := context.Background()
	memory.reset()
	enabled = false
	defer func() { enabled = false; memory.reset() }()

	if err := Set(ctx, "k1", map[string]int{"n": 2}, time.Minute); err != nil {
		t.Fatalf("Set: %v", err)
	}
	got, err := Get(ctx, "k1")
	if err != nil || got != `{"n":2}` {
		t.Fatalf("Get = %q, %v", got, err)
	}
	if ok, _ := Exists(ctx, "k1"); !ok {
		t.Fatal("Exists debia ser true")
	}

	if err := Set(ctx, "k2", "x", 0); err != nil {
		t.Fatalf("Set sin ttl: %v", err)
	}
	if err := Delete(ctx, "k1"); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	if _, err := Get(ctx, "k1"); err == nil {
		t.Fatal("tras Delete, Get debia fallar")
	}

	// DeletePattern soporta prefijo*.
	_ = Set(ctx, "search:a", 1, time.Minute)
	_ = Set(ctx, "search:b", 2, time.Minute)
	_ = Set(ctx, "otra", 3, time.Minute)
	if err := DeletePattern(ctx, "search:*"); err != nil {
		t.Fatalf("DeletePattern: %v", err)
	}
	for _, k := range []string{"search:a", "search:b"} {
		if ok, _ := Exists(ctx, k); ok {
			t.Fatalf("%s debia haberse borrado", k)
		}
	}
	if ok, _ := Exists(ctx, "otra"); !ok {
		t.Fatal("DeletePattern borro una clave que no tocaba")
	}
}

func TestMemoryTTL(t *testing.T) {
	ctx := context.Background()
	memory.reset()
	enabled = false
	defer func() { memory.reset() }()

	if err := Set(ctx, "corto", "v", 10*time.Millisecond); err != nil {
		t.Fatalf("Set: %v", err)
	}
	time.Sleep(20 * time.Millisecond)
	if _, err := Get(ctx, "corto"); err == nil {
		t.Fatal("la entrada debia haber caducado")
	}
}

func TestConnectEmptyUsesMemory(t *testing.T) {
	if err := Connect(""); err != nil {
		t.Fatalf("Connect vacio no debe fallar: %v", err)
	}
	if Enabled() {
		t.Fatal("sin URL, Redis debe quedar desactivado")
	}
	ctx := context.Background()
	if err := Set(ctx, "k", 1, time.Minute); err != nil {
		t.Fatalf("Set en memoria: %v", err)
	}
	if got, err := Get(ctx, "k"); err != nil || got != "1" {
		t.Fatalf("Get = %q, %v", got, err)
	}
	memory.reset()
}

// Si Redis no responde, el cliente no puede quedar vivo: wiki_worker decide
// con Client != nil y usaria un cliente roto en vez de la cache en memoria.
func TestConnectUnreachableDropsClient(t *testing.T) {
	if err := Connect("redis://127.0.0.1:1"); err == nil {
		t.Fatal("un Redis inalcanzable debe devolver error")
	}
	if Enabled() {
		t.Fatal("tras un fallo de conexion, Enabled debe ser false")
	}
	if Client != nil {
		t.Fatal("tras un fallo de conexion, Client debe quedar nil")
	}
	ctx := context.Background()
	if err := Set(ctx, "k", 1, time.Minute); err != nil {
		t.Fatalf("Set debe caer en memoria: %v", err)
	}
	memory.reset()
}
