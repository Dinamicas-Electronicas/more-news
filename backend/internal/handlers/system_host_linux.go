//go:build linux

// Datos de hardware para el panel System en la edición Linux nativa.
//
// getHardware() (system.go) consulta PowerShell en Windows; aquí se lee
// /proc/meminfo y statfs, sin ejecutar procesos externos.
// SPDX-License-Identifier: MIT
package handlers

import (
	"os"
	"strconv"
	"strings"
	"syscall"
)

func fillHostHardware(h *systemHardware) {
	if data, err := os.ReadFile("/proc/meminfo"); err == nil {
		total, avail := int64(0), int64(0)
		for _, line := range strings.Split(string(data), "\n") {
			fields := strings.Fields(line)
			if len(fields) < 2 {
				continue
			}
			value, err := strconv.ParseInt(fields[1], 10, 64)
			if err != nil {
				continue
			}
			switch fields[0] {
			case "MemTotal:":
				total = value
			case "MemAvailable:":
				avail = value
			case "MemFree:":
				if avail == 0 {
					avail = value
				}
			}
		}
		h.RAMTotalMB = total / 1024
		h.RAMFreeMB = avail / 1024
	}

	path := "/var/lib/more-news"
	if _, err := os.Stat(path); err != nil {
		path = "/"
	}
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err == nil {
		block := int64(st.Bsize)
		h.DiskTotalMB = int64(st.Blocks) * block / (1024 * 1024)
		h.DiskFreeMB = int64(st.Bavail) * block / (1024 * 1024)
	}
}
