//go:build windows

// Descarga e instalación de componentes desde el bucket público (R2/S3).
// SPDX-License-Identifier: MIT

package main

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"
)

type manifestComponent struct {
	ID            string `json:"id"`
	Title         string `json:"title"`
	URL           string `json:"url"`
	SHA256        string `json:"sha256"`
	Size          int64  `json:"size"`
	InstalledSize int64  `json:"installed_size"`
	Order         int    `json:"order"`
	Required      bool   `json:"required"`
}

type componentManifest struct {
	Schema     int                 `json:"schema"`
	Version    string              `json:"version"`
	Components []manifestComponent `json:"components"`
}

func manifestLocation(source string) string {
	base := source
	if !strings.HasSuffix(strings.ToLower(base), ".json") {
		base = strings.TrimRight(base, "/") + "/payload-manifest.json"
	}
	// Evita que Cloudflare sirva un manifiesto antiguo desde caché.
	if !strings.Contains(base, "?") {
		base += "?ts=" + strconv.FormatInt(time.Now().Unix(), 10)
	}
	return base
}

func fetchManifest(source string) (componentManifest, error) {
	var m componentManifest
	url := manifestLocation(source)
	client := &http.Client{Timeout: 30 * time.Second}
	resp, err := client.Get(url)
	if err != nil {
		return m, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return m, fmt.Errorf("manifiesto %s: HTTP %d", url, resp.StatusCode)
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return m, err
	}
	// PowerShell puede añadir BOM al escribir el manifiesto.
	data = bytes.TrimPrefix(data, []byte{0xEF, 0xBB, 0xBF})
	if err := json.Unmarshal(data, &m); err != nil {
		return m, err
	}
	if len(m.Components) == 0 {
		return m, fmt.Errorf("el manifiesto no tiene componentes")
	}
	sort.Slice(m.Components, func(i, j int) bool { return m.Components[i].Order < m.Components[j].Order })
	return m, nil
}

func fetchComponents(opt installOptions, source, dst string) error {
	m, err := fetchManifest(source)
	if err != nil {
		return err
	}
	cache := filepath.Join(opt.DataDir, "cache", opt.Version)
	if err := os.MkdirAll(cache, 0o755); err != nil {
		return err
	}
	for i, c := range m.Components {
		opt.report(2, "running", fmt.Sprintf("Descargando %s (%d/%d)", c.Title, i+1, len(m.Components)))
		fmt.Printf("componente %s (%d/%d): %s\n", c.ID, i+1, len(m.Components), c.Title)
		name := filepath.Base(c.URL)
		if i := strings.IndexByte(name, '?'); i >= 0 {
			name = name[:i]
		}
		dest := filepath.Join(cache, name)
		dlURL := c.URL
		if !strings.Contains(dlURL, "?") && len(c.SHA256) >= 12 {
			dlURL += "?v=" + c.SHA256[:12]
		}
		if err := downloadVerified(dlURL, dest, c.SHA256, c.Size, c.ID); err != nil {
			return err
		}
		fmt.Printf("extrayendo %s...\n", c.ID)
		if err := extractZip(dest, dst); err != nil {
			return fmt.Errorf("extrayendo %s: %w", c.ID, err)
		}
	}
	if _, err := os.Stat(filepath.Join(dst, "bin", "server.exe")); err != nil {
		return fmt.Errorf("los componentes descargados no contienen bin\\server.exe")
	}
	// Los ZIP ya están extraídos: no hace falta conservar 4,6 GB de caché.
	_ = os.RemoveAll(cache)
	return nil
}

type downloadProgress struct {
	r     io.Reader
	label string
	total int64
	done  int64
	last  time.Time
}

func (p *downloadProgress) Read(b []byte) (int, error) {
	n, err := p.r.Read(b)
	p.done += int64(n)
	if time.Since(p.last) >= 2*time.Second {
		p.last = time.Now()
		pct := 0
		if p.total > 0 {
			pct = int(p.done * 100 / p.total)
		}
		fmt.Printf("descargando %s: %.0f MB de %.0f MB (%d%%)\n",
			p.label, float64(p.done)/(1024*1024), float64(p.total)/(1024*1024), pct)
	}
	return n, err
}

func fileSHA256(path string) (string, error) {
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

func downloadVerified(url, dest, wantSHA string, size int64, label string) error {
	if fi, err := os.Stat(dest); err == nil && (size <= 0 || fi.Size() == size) {
		if got, err := fileSHA256(dest); err == nil && strings.EqualFold(got, wantSHA) {
			fmt.Printf("%s ya descargado y verificado\n", label)
			return nil
		}
	}
	part := dest + ".part"
	var start int64
	if fi, err := os.Stat(part); err == nil {
		start = fi.Size()
	}
	if size > 0 && start >= size {
		_ = os.Remove(part)
		start = 0
	}
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return err
	}
	if start > 0 {
		req.Header.Set("Range", fmt.Sprintf("bytes=%d-", start))
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	switch resp.StatusCode {
	case http.StatusOK:
		start = 0
	case http.StatusPartialContent:
	default:
		return fmt.Errorf("%s: HTTP %d", url, resp.StatusCode)
	}
	f, err := os.OpenFile(part, os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return err
	}
	if start == 0 {
		if err := f.Truncate(0); err != nil {
			f.Close()
			return err
		}
	}
	hasher := sha256.New()
	if start > 0 {
		if _, err := f.Seek(0, io.SeekStart); err != nil {
			f.Close()
			return err
		}
		if _, err := io.Copy(hasher, io.LimitReader(f, start)); err != nil {
			f.Close()
			return err
		}
	}
	if _, err := f.Seek(start, io.SeekStart); err != nil {
		f.Close()
		return err
	}
	total := size
	if resp.ContentLength > 0 {
		total = start + resp.ContentLength
	}
	reader := &downloadProgress{r: resp.Body, label: label, total: total, last: time.Now()}
	if _, err := io.Copy(io.MultiWriter(f, hasher), reader); err != nil {
		f.Close()
		return err
	}
	if err := f.Sync(); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	got := hex.EncodeToString(hasher.Sum(nil))
	if !strings.EqualFold(got, wantSHA) {
		_ = os.Remove(part)
		return fmt.Errorf("SHA-256 de %s no coincide (esperado %s, obtenido %s)", label, wantSHA, got)
	}
	_ = os.Remove(dest)
	return os.Rename(part, dest)
}

func extractZip(zipPath, dest string) error {
	r, err := zip.OpenReader(zipPath)
	if err != nil {
		return err
	}
	defer r.Close()
	root := filepath.Clean(dest) + string(os.PathSeparator)
	files := 0
	start := time.Now()
	for _, zf := range r.File {
		name := filepath.Clean(filepath.FromSlash(zf.Name))
		if name == "." {
			continue
		}
		target := filepath.Join(dest, name)
		if !strings.HasPrefix(filepath.Clean(target)+string(os.PathSeparator), root) {
			return fmt.Errorf("ruta no válida en el ZIP: %s", zf.Name)
		}
		if zf.FileInfo().IsDir() {
			if err := os.MkdirAll(target, 0o755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return err
		}
		in, err := zf.Open()
		if err != nil {
			return err
		}
		out, err := os.OpenFile(target, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
		if err != nil {
			in.Close()
			return err
		}
		if _, err := io.Copy(out, in); err != nil {
			out.Close()
			in.Close()
			return err
		}
		out.Close()
		in.Close()
		files++
		if files%500 == 0 {
			fmt.Printf("extrayendo %s: %d archivos (%s)\n", filepath.Base(zipPath), files, time.Since(start).Round(time.Second))
		}
	}
	fmt.Printf("extraído %s: %d archivos (%s)\n", filepath.Base(zipPath), files, time.Since(start).Round(time.Second))
	return nil
}
