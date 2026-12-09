//go:build !linux

// Stub para que el árbol de la edición Linux siga compilando en otros
// sistemas (no se distribuye fuera de Linux).
// SPDX-License-Identifier: MIT
package handlers

func fillHostHardware(*systemHardware) {}
