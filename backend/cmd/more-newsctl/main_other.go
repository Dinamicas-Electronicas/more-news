//go:build !windows

// more-newsctl solo se compila para Windows; este stub permite que `go test ./...`
// siga funcionando en Linux.
package main

import (
	"fmt"
	"os"
)

func main() {
	fmt.Fprintln(os.Stderr, "more-newsctl solo está disponible en Windows")
	os.Exit(1)
}
