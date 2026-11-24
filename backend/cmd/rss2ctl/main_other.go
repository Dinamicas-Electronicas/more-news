//go:build !windows

// rss2ctl solo se compila para Windows; este stub permite que `go test ./...`
// siga funcionando en Linux/Docker.
package main

import (
	"fmt"
	"os"
)

func main() {
	fmt.Fprintln(os.Stderr, "rss2ctl solo está disponible en Windows")
	os.Exit(1)
}
