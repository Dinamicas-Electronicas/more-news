// More News — Agregador multilingüe de noticias RSS
// Copyright (c) 2026 Dinámicas Electrónicas <dinamicas.electronicas@gmail.com>
// SPDX-License-Identifier: MIT

package cache

import (
	"strings"
	"sync"
	"time"
)

// Almacen en memoria para despliegues sin Redis (por ejemplo, la instalacion
// Windows todo-en-uno). Mantiene la misma semantica que usa el resto del
// codigo: Set guarda JSON, Get lo devuelve, los TTL y los patrones "prefijo*"
// funcionan igual. No sustituye a Redis en multi-instancia: cada proceso tiene
// su propia cache, igual que si Redis estuviera caido.

type memoryEntry struct {
	data    []byte
	expires time.Time // cero = sin caducidad
}

type memoryStore struct {
	mu    sync.RWMutex
	items map[string]memoryEntry
}

var memory = &memoryStore{items: make(map[string]memoryEntry)}

func (m *memoryStore) set(key string, data []byte, ttl time.Duration) {
	var expires time.Time
	if ttl > 0 {
		expires = time.Now().Add(ttl)
	}
	m.mu.Lock()
	m.items[key] = memoryEntry{data: data, expires: expires}
	m.mu.Unlock()
}

func (m *memoryStore) get(key string) ([]byte, bool) {
	m.mu.RLock()
	e, ok := m.items[key]
	m.mu.RUnlock()
	if !ok {
		return nil, false
	}
	if !e.expires.IsZero() && time.Now().After(e.expires) {
		m.mu.Lock()
		delete(m.items, key)
		m.mu.Unlock()
		return nil, false
	}
	return e.data, true
}

func (m *memoryStore) del(keys ...string) {
	m.mu.Lock()
	for _, k := range keys {
		delete(m.items, k)
	}
	m.mu.Unlock()
}

// delPattern solo soporta el patron "prefijo*", que es el unico que usa el
// proyecto (search:*, feedlist:*, news:{id}:*, entities:{tipo}:*).
func (m *memoryStore) delPattern(pattern string) {
	prefix := strings.TrimSuffix(pattern, "*")
	m.mu.Lock()
	for k := range m.items {
		if strings.HasPrefix(k, prefix) {
			delete(m.items, k)
		}
	}
	m.mu.Unlock()
}

func (m *memoryStore) exists(key string) bool {
	_, ok := m.get(key)
	return ok
}

func (m *memoryStore) reset() {
	m.mu.Lock()
	m.items = make(map[string]memoryEntry)
	m.mu.Unlock()
}
