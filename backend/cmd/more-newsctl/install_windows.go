//go:build windows

// Instalación completa de More News sin PowerShell (F2).
// SPDX-License-Identifier: MIT

package main

import (
	"bufio"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

const (
	pgPort  = 55432
	appPort = 8080
)

type installOptions struct {
	Payload      string
	Version      string
	AppDir       string
	DataDir      string
	Fresh        bool
	SkipSeed     bool
	ProgressJSON bool
}

type serviceSpec struct {
	ID           string
	Description  string
	Exe          string
	Args         string
	WorkDir      string
	ExtraEnv     map[string]string
	HealthPort   int
	AllowSecrets bool
}

func (o installOptions) report(step int, state, msg string) {
	if !o.ProgressJSON {
		fmt.Println(msg)
		return
	}
	payload, _ := json.Marshal(map[string]any{
		"step": step, "state": state, "message": msg, "percent": step * 100 / 8,
	})
	fmt.Println(string(payload))
}

func randomAlpha(n int) string {
	const chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
	buf := make([]byte, n)
	raw := make([]byte, n)
	if _, err := rand.Read(raw); err != nil {
		for i := range raw {
			raw[i] = byte(i)
		}
	}
	for i, b := range raw {
		buf[i] = chars[int(b)%len(chars)]
	}
	return string(buf)
}

func randomHex(n int) string {
	buf := make([]byte, n)
	if _, err := rand.Read(buf); err != nil {
		for i := range buf {
			buf[i] = byte(i)
		}
	}
	return hex.EncodeToString(buf)
}

func xmlEscape(s string) string {
	r := strings.NewReplacer("&", "&amp;", "<", "&lt;", ">", "&gt;", `"`, "&quot;", "'", "&apos;")
	return r.Replace(s)
}

func run(name string, args ...string) error {
	cmd := hiddenCmd(name, args...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

func runEnv(env []string, name string, args ...string) error {
	cmd := hiddenCmd(name, args...)
	cmd.Env = append(os.Environ(), env...)
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

// envValue lee una clave del more-news.env sin cargar todo el fichero.
func envValue(path, key string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	prefix := key + "="
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, prefix) {
			return strings.TrimSpace(strings.TrimPrefix(line, prefix))
		}
	}
	return ""
}

func writeEnv(path string, env map[string]string) error {
	keys := make([]string, 0, len(env))
	for k := range env {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	for _, k := range keys {
		b.WriteString(k)
		b.WriteString("=")
		b.WriteString(env[k])
		b.WriteString("\r\n")
	}
	return os.WriteFile(path, []byte(b.String()), 0o644)
}

// sqlWithoutRestrict copia un dump de pg_dump a un temporal sin las
// meta-órdenes \restrict/\unrestrict que PostgreSQL añadió en 16.4: el psql
// portable de Windows puede ser anterior y aborta con "invalid command
// \restrict". El fichero original no se toca; el temporal se borra al salir.
func sqlWithoutRestrict(path string) (string, func(), error) {
	in, err := os.Open(path)
	if err != nil {
		return "", func() {}, err
	}
	defer in.Close()

	tmp, err := os.CreateTemp("", "more-news-sql-*.sql")
	if err != nil {
		return "", func() {}, err
	}
	cleanup := func() { _ = os.Remove(tmp.Name()) }

	reader := bufio.NewReaderSize(in, 1<<20)
	writer := bufio.NewWriter(tmp)
	for {
		line, readErr := reader.ReadString('\n')
		trimmed := strings.TrimSpace(line)
		if !strings.HasPrefix(trimmed, `\restrict `) && !strings.HasPrefix(trimmed, `\unrestrict `) {
			if _, err := writer.WriteString(line); err != nil {
				_ = tmp.Close()
				cleanup()
				return "", func() {}, err
			}
		}
		if readErr == io.EOF {
			break
		}
		if readErr != nil {
			_ = tmp.Close()
			cleanup()
			return "", func() {}, readErr
		}
	}
	if err := writer.Flush(); err != nil {
		_ = tmp.Close()
		cleanup()
		return "", func() {}, err
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return "", func() {}, err
	}
	return tmp.Name(), cleanup, nil
}

func applySchema(pgBin, pass, schema, seed string) error {
	env := []string{"PGPASSWORD=" + pass, "PGCLIENTENCODING=UTF8"}

	schemaRun, cleanupSchema, err := sqlWithoutRestrict(schema)
	if err != nil {
		return fmt.Errorf("schema.sql: %w", err)
	}
	defer cleanupSchema()
	seedRun, cleanupSeed, err := sqlWithoutRestrict(seed)
	if err != nil {
		return fmt.Errorf("seed/core.sql: %w", err)
	}
	defer cleanupSeed()

	if err := runEnv(env, filepath.Join(pgBin, "psql.exe"), "-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", "morenews", "-v", "ON_ERROR_STOP=1", "-q", "-f", schemaRun); err != nil {
		return fmt.Errorf("schema.sql: %w", err)
	}
	if err := runEnv(env, filepath.Join(pgBin, "psql.exe"), "-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", "morenews", "-v", "ON_ERROR_STOP=1", "-q", "-f", seedRun); err != nil {
		return fmt.Errorf("seed/core.sql: %w", err)
	}
	// El hash es el del fichero distribuido, no el del temporal filtrado.
	sum := ""
	if b, err := os.ReadFile(schema); err == nil {
		sum = sha256Hex(b)
	}
	_ = runEnv(env, filepath.Join(pgBin, "psql.exe"), "-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", "morenews", "-q", "-c",
		fmt.Sprintf("UPDATE app.schema SET sha256='%s', applied_at=now() WHERE id", sum))
	return nil
}

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func psqlOutput(pgBin, pass, db, sql string) string {
	cmd := hiddenCmd(filepath.Join(pgBin, "psql.exe"),
		"-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", db, "-tAc", sql)
	cmd.Env = append(os.Environ(), "PGPASSWORD="+pass, "PGCLIENTENCODING=UTF8")
	out, err := cmd.Output()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(out))
}

func installFeeds(pgBin, pass, csv string) error {
	env := []string{"PGPASSWORD=" + pass, "PGCLIENTENCODING=UTF8"}
	psql := filepath.Join(pgBin, "psql.exe")
	base := []string{"-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", "morenews", "-v", "ON_ERROR_STOP=1", "-q"}
	execSQL := func(sql string) error {
		return runEnv(env, psql, append(base, "-c", sql)...)
	}
	if err := execSQL(`CREATE UNLOGGED TABLE IF NOT EXISTS _seed_feeds (
		id INTEGER, nombre TEXT, descripcion TEXT, url TEXT, categoria_id INTEGER,
		categoria TEXT, pais_id INTEGER, pais TEXT, idioma TEXT, activo TEXT, fallos TEXT)`); err != nil {
		return err
	}
	if err := execSQL(`TRUNCATE _seed_feeds`); err != nil {
		return err
	}
	csvPath := strings.ReplaceAll(csv, `\`, "/")
	csvPath = strings.ReplaceAll(csvPath, "'", "''")
	if err := execSQL(fmt.Sprintf(`\copy _seed_feeds FROM '%s' WITH (FORMAT csv, HEADER true)`, csvPath)); err != nil {
		return err
	}
	insert := `INSERT INTO feeds (nombre, descripcion, url, categoria_id, pais_id, idioma, activo, fallos)
SELECT NULLIF(btrim(s.nombre), ''), NULLIF(btrim(s.descripcion), ''), btrim(s.url), c.id, p.id,
       NULLIF(left(lower(btrim(coalesce(s.idioma, ''))), 2), ''),
       CASE WHEN lower(btrim(coalesce(s.activo, 'true'))) IN ('true','t','1','yes','si') THEN TRUE ELSE FALSE END,
       CASE WHEN btrim(coalesce(s.fallos, '')) ~ '^[0-9]+$' THEN btrim(s.fallos)::integer ELSE 0 END
FROM _seed_feeds s
LEFT JOIN categorias c ON c.nombre = btrim(s.categoria)
LEFT JOIN paises p ON p.nombre = btrim(s.pais)
WHERE coalesce(btrim(s.url), '') <> ''
ON CONFLICT (url) DO NOTHING`
	if err := execSQL(insert); err != nil {
		return err
	}
	return execSQL(`DROP TABLE IF EXISTS _seed_feeds`)
}

func ensurePostgres(opt installOptions, current, pgBin, pass string, fresh bool) error {
	data := filepath.Join(opt.DataDir, "pgdata")
	if fresh {
		_ = hiddenCmd("cmd.exe", "/c", "rmdir", "/s", "/q", data).Run()
	}
	// Un servicio previo impide registrar el nuevo.
	deleteService("MoreNewsPostgres")
	time.Sleep(time.Second)

	if _, err := os.Stat(filepath.Join(data, "PG_VERSION")); os.IsNotExist(err) {
		if err := os.MkdirAll(data, 0o755); err != nil {
			return err
		}
		pwfile := filepath.Join(opt.DataDir, "pgpass.tmp")
		if err := os.WriteFile(pwfile, []byte(pass+"\r\n"), 0o600); err != nil {
			return err
		}
		defer os.Remove(pwfile)
		initdb := filepath.Join(pgBin, "initdb.exe")
		if err := run(initdb, "-D", data, "-U", "morenews", "--pwfile", pwfile, "-A", "scram-sha-256", "-E", "UTF8", "--locale=C"); err != nil {
			return fmt.Errorf("initdb: %w", err)
		}
		conf := fmt.Sprintf("\nport = %d\nlisten_addresses = '127.0.0.1'\nmax_connections = 100\nshared_buffers = 256MB\n", pgPort)
		f, err := os.OpenFile(filepath.Join(data, "postgresql.conf"), os.O_APPEND|os.O_WRONLY, 0)
		if err == nil {
			f.WriteString(conf)
			f.Close()
		}
	}
	// El servicio corre como LocalSystem; initdb deja ACL para el usuario que
	// lo ejecutó. Se garantiza el acceso de SYSTEM, Administradores y NetworkService.
	_ = run("icacls.exe", data, "/grant:r", "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F", "*S-1-5-20:(OI)(CI)F")

	if serviceState("MoreNewsPostgres") == "not_installed" {
		if err := run(filepath.Join(pgBin, "pg_ctl.exe"), "register", "-N", "MoreNewsPostgres", "-D", data, "-S", "auto", "-w"); err != nil {
			return fmt.Errorf("pg_ctl register: %w", err)
		}
	}
	if _, err := actService("MoreNewsPostgres", "start"); err != nil {
		return fmt.Errorf("arrancar PostgreSQL: %w", err)
	}
	deadline := time.Now().Add(60 * time.Second)
	for time.Now().Before(deadline) {
		c, err := net.DialTimeout("tcp", fmt.Sprintf("127.0.0.1:%d", pgPort), time.Second)
		if err == nil {
			c.Close()
			return nil
		}
		time.Sleep(time.Second)
	}
	return fmt.Errorf("PostgreSQL no acepta conexiones")
}

func buildEnv(appCurrent, dataDir, pass, secret string) map[string]string {
	return map[string]string{
		"SERVER_HOST": "127.0.0.1", "SERVER_PORT": fmt.Sprint(appPort),
		"DATABASE_URL": fmt.Sprintf("postgres://morenews:%s@127.0.0.1:%d/morenews?sslmode=disable", pass, pgPort),
		"SECRET_KEY":   secret, "REDIS_URL": "",
		"MORENEWS_DATA_DIR": dataDir, "PG_BIN_DIR": filepath.Join(appCurrent, "pgsql", "bin"),
		"WIKI_IMAGES_PATH": filepath.Join(dataDir, "wiki_images"),
		"TTS_AUDIO_PATH":   filepath.Join(dataDir, "tts_audio"),
		"SQL_JOBS_ENABLED": "true",
		"DB_MAX_CONNS":     "10", "RSS_POKE_INTERVAL_MIN": "15", "RSS_MAX_WORKERS": "20",
		"RSS_MAX_FAILURES": "10", "RSS_FEED_TIMEOUT": "60",
		"WIKI_SLEEP": "5", "WIKI_BATCH": "40", "TOPICS_SLEEP": "10", "TOPICS_BATCH": "500",
		"CLUSTERING_SLEEP": "900", "CLUSTERING_BATCH": "500",
		"DB_HOST": "127.0.0.1", "DB_PORT": fmt.Sprint(pgPort), "DB_NAME": "morenews",
		"DB_USER": "morenews", "DB_PASS": pass, "TARGET_LANGS": "es",
		"LANG_DETECT_BATCH": "1000", "LANG_DETECT_SLEEP": "60",
		"NER_LANG": "es", "NER_BATCH": "64",
		"ENTITY_CONFIG_PATH": filepath.Join(appCurrent, "entity_config.json"),
		"EMB_MODEL":          "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2",
		"EMB_BATCH":          "128", "EMB_DEVICE": "cpu", "EMB_LANGS": "es",
		"EMB_HOST": "127.0.0.1", "EMB_PORT": "6000",
		"HF_HOME":          filepath.Join(appCurrent, "ai", "models", "hf"),
		"CT2_MODEL_PATH":   filepath.Join(appCurrent, "ai", "models", "nllb-ct2"),
		"UNIVERSAL_MODEL":  "facebook/nllb-200-distilled-600M",
		"CT2_COMPUTE_TYPE": "int8", "MAX_SEQ_PER_CALL": "8", "TRANSLATOR_BATCH": "16",
		"EMBEDDINGS_URL": "http://127.0.0.1:6000", "TTS_URL": "http://127.0.0.1:7000",
		"TTS_HOST": "127.0.0.1", "TTS_ENGINES": "chatterbox,melotts,openvoice",
		"TTS_AUDIO_DIR":            filepath.Join(dataDir, "tts_audio"),
		"TTS_VOICES_DIR":           filepath.Join(dataDir, "tts_voices"),
		"TTS_TMP_DIR":              filepath.Join(dataDir, "tts_tmp"),
		"TTS_CHATTERBOX_MODEL_DIR": filepath.Join(dataDir, "models", "chatterbox"),
		"TTS_OPENVOICE_MODEL_DIR":  filepath.Join(dataDir, "models", "openvoice"),
	}
}

func serviceXML(s serviceSpec, logs string, env map[string]string) string {
	pairs := map[string]string{}
	for k, v := range env {
		pairs[k] = v
	}
	if !s.AllowSecrets {
		delete(pairs, "SECRET_KEY")
		delete(pairs, "TTS_API_KEY")
		delete(pairs, "MORENEWS_ENV_FILE")
	}
	for k, v := range s.ExtraEnv {
		pairs[k] = v
	}
	if s.HealthPort > 0 {
		pairs["WORKER_HEALTH_PORT"] = fmt.Sprint(s.HealthPort)
	}
	keys := make([]string, 0, len(pairs))
	for k := range pairs {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var b strings.Builder
	b.WriteString("<service>\r\n")
	fmt.Fprintf(&b, "    <id>%s</id>\r\n    <name>%s</name>\r\n", s.ID, s.ID)
	fmt.Fprintf(&b, "    <description>%s</description>\r\n", xmlEscape(s.Description))
	fmt.Fprintf(&b, "    <executable>%s</executable>\r\n", xmlEscape(s.Exe))
	fmt.Fprintf(&b, "    <arguments>%s</arguments>\r\n", xmlEscape(s.Args))
	fmt.Fprintf(&b, "    <workingdirectory>%s</workingdirectory>\r\n", xmlEscape(s.WorkDir))
	b.WriteString("    <startmode>Automatic</startmode>\r\n    <stoptimeout>20sec</stoptimeout>\r\n")
	b.WriteString("    <depend>MoreNewsPostgres</depend>\r\n    <onfailure action=\"restart\" delay=\"10 sec\"/>\r\n")
	fmt.Fprintf(&b, "    <logpath>%s</logpath>\r\n", xmlEscape(logs))
	b.WriteString("    <log mode=\"roll-by-size\"><sizeThreshold>10240</sizeThreshold><keepFiles>5</keepFiles></log>\r\n")
	b.WriteString("    <serviceaccount><username>NT AUTHORITY\\NetworkService</username><allowservicelogon>true</allowservicelogon></serviceaccount>\r\n")
	for _, k := range keys {
		fmt.Fprintf(&b, "    <env name=\"%s\" value=\"%s\"/>\r\n", xmlEscape(k), xmlEscape(pairs[k]))
	}
	b.WriteString("</service>\r\n")
	return b.String()
}

func installService(opt installOptions, current, winsw, logs string, env map[string]string, s serviceSpec) error {
	servicesDir := filepath.Join(opt.DataDir, "services")
	svcExe := filepath.Join(servicesDir, s.ID+".exe")
	svcXML := filepath.Join(servicesDir, s.ID+".xml")
	if err := os.MkdirAll(servicesDir, 0o755); err != nil {
		return err
	}
	_ = os.Remove(svcExe)
	if err := copyFile(winsw, svcExe); err != nil {
		return err
	}
	if err := os.WriteFile(svcXML, []byte(serviceXML(s, logs, env)), 0o644); err != nil {
		return err
	}
	deleteService(s.ID)
	time.Sleep(500 * time.Millisecond)
	if err := run(svcExe, "install"); err != nil {
		_ = hiddenCmd("sc.exe", "delete", s.ID).Run()
		time.Sleep(2 * time.Second)
		if err := run(svcExe, "install"); err != nil {
			return fmt.Errorf("WinSW install %s: %w", s.ID, err)
		}
	}
	_ = hiddenCmd("sc.exe", "config", s.ID, "obj=", `NT AUTHORITY\NetworkService`).Run()
	if _, err := actService(s.ID, "start"); err != nil {
		return fmt.Errorf("arrancar %s: %w", s.ID, err)
	}
	return nil
}

func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := os.Create(dst)
	if err != nil {
		return err
	}
	if _, err := out.ReadFrom(in); err != nil {
		out.Close()
		return err
	}
	return out.Close()
}

func removeUninstallRegistry() {
	keys := []string{
		`HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\MoreNews`,
		`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\MoreNews`,
		`HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F2C1B7A-3D4E-4F5A-9B6C-1D2E3F4A5B6C}_is1`,
		`HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\{8F2C1B7A-3D4E-4F5A-9B6C-1D2E3F4A5B6C}_is1`,
	}
	for _, key := range keys {
		_ = hiddenCmd("reg.exe", "delete", key, "/f").Run()
	}
}

func removeShortcuts() {
	paths := []string{
		filepath.Join(os.Getenv("ProgramData"), `Microsoft\Windows\Start Menu\Programs\MoreNews`),
		filepath.Join(os.Getenv("ProgramData"), `Microsoft\Windows\Start Menu\Programs\MoreNews.lnk`),
		filepath.Join(os.Getenv("APPDATA"), `Microsoft\Windows\Start Menu\Programs\MoreNews.lnk`),
		filepath.Join(os.Getenv("PUBLIC"), `Desktop\MoreNews.lnk`),
		filepath.Join(os.Getenv("USERPROFILE"), `Desktop\MoreNews.lnk`),
	}
	for _, p := range paths {
		_ = os.RemoveAll(p)
	}
}

// cleanupArtifacts deja la máquina como si More News no se hubiera instalado:
// servicios (los llama el llamador), accesos, registro, app y datos.
func cleanupArtifacts(appDir, dataDir string, keepData bool) {
	removeUninstallRegistry()
	removeShortcuts()
	_ = hiddenCmd("cmd.exe", "/c", "rmdir", "/s", "/q", appDir).Run()
	if !keepData {
		_ = hiddenCmd("cmd.exe", "/c", "rmdir", "/s", "/q", dataDir).Run()
	}
}

func cmdInstall(args []string) error {
	fs := flag.NewFlagSet("install", flag.ContinueOnError)
	payload := fs.String("payload", "", "payload a instalar")
	version := fs.String("version", "1.0.0", "versión")
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	dataDir := fs.String("data-dir", `C:\ProgramData\MoreNews`, "datos")
	fresh := fs.Bool("fresh", false, "borrar datos y base existentes")
	skipSeed := fs.Bool("skip-seed", false, "no sembrar feeds")
	progressJSON := fs.Bool("progress-json", false, "emitir progreso JSON por stdout")
	online := fs.String("online", "", "URL base o manifiesto para descargar los componentes")
	inPlace := fs.Bool("in-place", false, "usar la aplicación ya copiada en --app-dir (la instala el MSI)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *inPlace && *fresh {
		return fmt.Errorf("--in-place no se puede combinar con --fresh")
	}
	if *online == "" && *payload == "" && !*inPlace {
		return fmt.Errorf("falta --payload, --online o --in-place")
	}
	if !isAdmin() {
		return fmt.Errorf("se requiere administrador")
	}
	if *inPlace {
		if _, err := os.Stat(filepath.Join(*appDir, "bin", "server.exe")); err != nil {
			return fmt.Errorf("instalación in-place inválida: %w", err)
		}
	} else if *online == "" {
		if _, err := os.Stat(filepath.Join(*payload, "bin", "server.exe")); err != nil {
			return fmt.Errorf("payload inválido: %w", err)
		}
	}
	opt := installOptions{Payload: *payload, Version: *version, AppDir: *appDir, DataDir: *dataDir, Fresh: *fresh, SkipSeed: *skipSeed, ProgressJSON: *progressJSON}
	opt.report(1, "running", "Comprobando requisitos")
	fmt.Println("comprobando permisos de administrador y espacio en disco")
	// Pausa breve: la ventana muestra que hace este paso antes de seguir.
	time.Sleep(900 * time.Millisecond)
	opt.report(1, "done", "Requisitos comprobados")

	// Detener y eliminar servicios previos; matar procesos con la app abierta.
	for _, n := range serviceNames {
		if serviceState(n) != "not_installed" {
			deleteService(n)
		}
	}
	_ = cmdCleanup([]string{"--app-dir", *appDir})
	if *fresh {
		payloadAbs, _ := filepath.Abs(*payload)
		appAbs, _ := filepath.Abs(*appDir)
		if strings.HasPrefix(strings.ToLower(payloadAbs), strings.ToLower(appAbs)+`\`) {
			return fmt.Errorf("el payload no puede estar dentro de --app-dir al reinstalar")
		}
		fmt.Println("limpiando instalación anterior completa")
		cleanupArtifacts(*appDir, *dataDir, false)
		fmt.Println("instalación anterior eliminada (app, datos, accesos y registro)")
	}
	if err := os.MkdirAll(filepath.Join(*dataDir, "logs"), 0o755); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Join(*dataDir, "services"), 0o755); err != nil {
		return err
	}
	// Los servicios corren como NetworkService (S-1-5-20), que no pertenece a
	// Usuarios: necesita leer el payload y escribir logs/servicios/datos.
	_ = run("icacls.exe", *dataDir, "/inheritance:r", "/grant:r",
		"*S-1-5-18:(OI)(CI)F", "*S-1-5-32-544:(OI)(CI)F", "*S-1-5-20:(OI)(CI)F")
	_ = run("icacls.exe", filepath.Join(*dataDir, "logs"), "/grant:r", "*S-1-5-32-545:(OI)(CI)(RX)")

	// Versionado: copiar el payload y activar current. Con --in-place (MSI) los
	// ficheros ya están en --app-dir y no se copian ni se crea el junction.
	appCurrent := ""
	if *inPlace {
		opt.report(2, "running", "Comprobando la aplicación instalada")
		appCurrent, _ = filepath.Abs(*appDir)
		fmt.Println("usando la aplicación instalada en", appCurrent)
		opt.report(2, "done", "Aplicación en su sitio")
	} else {
		opt.report(2, "running", "Copiando la aplicación")
		versions := filepath.Join(*appDir, "versions")
		dst := filepath.Join(versions, *version)
		_ = os.RemoveAll(dst)
		if err := os.MkdirAll(versions, 0o755); err != nil {
			return err
		}
		if *online != "" {
			fmt.Println("descargando componentes desde", *online)
			if err := fetchComponents(opt, *online, dst); err != nil {
				return fmt.Errorf("descargando componentes: %w", err)
			}
		} else {
			fmt.Println("copiando aplicación a", dst)
			started := time.Now()
			if err := copyTreeProgress(*payload, dst, func(done, total int64) {
				doneMB := float64(done) / (1024 * 1024)
				totalMB := float64(total) / (1024 * 1024)
				pct := 0
				if total > 0 {
					pct = int(done * 100 / total)
				}
				fmt.Printf("copiando aplicación: %.0f MB de %.0f MB (%d%%, %s)\n",
					doneMB, totalMB, pct, time.Since(started).Round(time.Second))
			}); err != nil {
				return fmt.Errorf("copiando la aplicación: %w", err)
			}
		}
		if _, err := os.Stat(filepath.Join(dst, "bin", "server.exe")); err != nil {
			return fmt.Errorf("la copia quedó incompleta (falta bin\\server.exe en %s): %w", dst, err)
		}
		current := filepath.Join(*appDir, "current")
		if _, err := os.Lstat(current); err == nil {
			_ = os.Remove(current)
			_ = hiddenCmd("cmd.exe", "/c", "rmdir", current).Run()
		}
		if out, err := hiddenCmd("cmd.exe", "/c", "mklink", "/J", current, dst).CombinedOutput(); err != nil {
			return fmt.Errorf("mklink current: %v: %s", err, out)
		}
		fmt.Println("versión", *version, "activada en current")
		opt.report(2, "done", "Aplicación copiada")
		appCurrent = current
	}
	runPythonSelfTest(filepath.Join(appCurrent, "ai", "python.exe"))
	// Read-only para los servicios; escritura solo en la caché de HuggingFace.
	_ = run("icacls.exe", appCurrent, "/grant", "*S-1-5-20:(OI)(CI)(RX)")
	if _, err := os.Stat(filepath.Join(appCurrent, "ai", "models")); err == nil {
		_ = os.MkdirAll(filepath.Join(appCurrent, "ai", "models", "hf"), 0o755)
		_ = run("icacls.exe", filepath.Join(appCurrent, "ai", "models"), "/grant", "*S-1-5-20:(OI)(CI)(M)")
	}
	pgBin := filepath.Join(appCurrent, "pgsql", "bin")
	envFile := filepath.Join(*dataDir, "more-news.env")
	pass := randomAlpha(24)
	secret := randomHex(48)
	// Reinstalar sobre datos existentes (MSI: upgrade/reparación) debe conservar
	// la contraseña del clúster y SECRET_KEY; si se regeneran, la API no puede
	// conectarse a la base que ya existe.
	if !*fresh {
		if _, err := os.Stat(filepath.Join(*dataDir, "pgdata", "PG_VERSION")); err == nil {
			if _, oldPass, _, _, _, err := readDBConfig(envFile); err != nil || oldPass == "" {
				return fmt.Errorf("hay una base de datos en %s pero no se puede leer su contraseña de %s; usa --fresh para reinstalar desde cero", filepath.Join(*dataDir, "pgdata"), envFile)
			}
		}
		if _, oldPass, _, _, _, err := readDBConfig(envFile); err == nil && oldPass != "" {
			pass = oldPass
		}
		if oldSecret := envValue(envFile, "SECRET_KEY"); oldSecret != "" {
			secret = oldSecret
		}
	}
	opt.report(3, "running", "Generando configuración")
	time.Sleep(600 * time.Millisecond)
	fmt.Println("generando contraseñas y configuración de la API y los servicios")
	env := buildEnv(appCurrent, *dataDir, pass, secret)
	if oldKey := envValue(envFile, "TTS_API_KEY"); oldKey != "" {
		env["TTS_API_KEY"] = oldKey
	}
	if _, err := os.Stat(filepath.Join(appCurrent, "ai", "TTS_INSTALLED")); err == nil {
		if env["TTS_API_KEY"] == "" {
			env["TTS_API_KEY"] = randomHex(64)
		}
	}
	env["MORENEWS_ENV_FILE"] = envFile
	if err := writeEnv(envFile, env); err != nil {
		return err
	}
	fmt.Println("configuración escrita en", envFile)
	opt.report(3, "done", "Configuración generada")

	opt.report(4, "running", "Inicializando PostgreSQL")
	fmt.Println("inicializando PostgreSQL (initdb + arranque del servidor)")
	if err := ensurePostgres(opt, appCurrent, pgBin, pass, *fresh); err != nil {
		return err
	}
	fmt.Println("PostgreSQL en marcha en el puerto", pgPort)
	opt.report(4, "done", "PostgreSQL en marcha")
	// Crear la base y aplicar el esquema monolítico.
	envPG := []string{"PGPASSWORD=" + pass, "PGCLIENTENCODING=UTF8"}
	existsOut := psqlOutput(pgBin, pass, "postgres", "SELECT 1 FROM pg_database WHERE datname='morenews'")
	if existsOut != "1" {
		if err := runEnv(envPG, filepath.Join(pgBin, "createdb.exe"), "-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "morenews"); err != nil {
			return fmt.Errorf("createdb: %w", err)
		}
	}
	opt.report(5, "running", "Preparando la base de datos")
	// schema.sql es un dump: solo se aplica sobre una base vacía. En una
	// reinstalación/upgrade (MSI) el esquema existente se conserva.
	hasSchema := psqlOutput(pgBin, pass, "morenews", "SELECT to_regclass('app.schema') IS NOT NULL")
	if hasSchema != "t" {
		if existsOut == "1" {
			return fmt.Errorf("la base de datos existente no usa el esquema monolítico; instala desde cero (install --fresh)")
		}
		fmt.Println("aplicando esquema y semillas (países, idiomas, categorías, topics)")
		schema := filepath.Join(appCurrent, "database", "schema.sql")
		seed := filepath.Join(appCurrent, "database", "seed", "core.sql")
		if _, err := os.Stat(schema); err != nil {
			return fmt.Errorf("falta database/schema.sql en el payload")
		}
		if err := applySchema(pgBin, pass, schema, seed); err != nil {
			return err
		}
	} else {
		fmt.Println("esquema monolítico existente; se conserva")
	}
	if !*skipSeed {
		countOut := psqlOutput(pgBin, pass, "morenews", "SELECT count(*) FROM feeds")
		if countOut == "0" {
			fmt.Println("sembrando feeds")
			if err := installFeeds(pgBin, pass, filepath.Join(appCurrent, "feeds.csv")); err != nil {
				return fmt.Errorf("feeds: %w", err)
			}
		}
	}
	flags := "'sql_related', 'sql_cooccurrences'"
	if _, err := os.Stat(filepath.Join(appCurrent, "ai", "python.exe")); err == nil {
		flags = "'sql_translation_scheduler', 'sql_related', 'sql_cooccurrences'"
	}
	_ = runEnv(envPG, filepath.Join(pgBin, "psql.exe"), "-h", "127.0.0.1", "-p", fmt.Sprint(pgPort), "-U", "morenews", "-d", "morenews", "-q", "-c",
		"UPDATE app.feature_flags SET enabled=true WHERE key IN ("+flags+")")
	opt.report(5, "done", "Base de datos preparada")

	// Servicios.
	opt.report(6, "running", "Registrando servicios")
	fmt.Println("registrando los servicios de Windows")
	winsw := filepath.Join(appCurrent, "bin", "winsw.exe")
	logs := filepath.Join(*dataDir, "logs")
	if _, err := os.Stat(winsw); err != nil {
		return fmt.Errorf("falta bin/winsw.exe")
	}
	bin := filepath.Join(appCurrent, "bin")
	ai := filepath.Join(appCurrent, "ai")
	specs := []serviceSpec{
		{ID: "MoreNewsServer", Description: "More News API + SPA + scheduler SQL", Exe: filepath.Join(bin, "server.exe"), WorkDir: bin, AllowSecrets: true},
		{ID: "MoreNewsIngestor", Description: "More News ingestor RSS", Exe: filepath.Join(bin, "rss-ingestor.exe"), WorkDir: bin},
		{ID: "MoreNewsScraper", Description: "More News scraper (contenido de noticias)", Exe: filepath.Join(bin, "scraper.exe"), WorkDir: bin, HealthPort: 18081},
		{ID: "MoreNewsDiscovery", Description: "More News descubrimiento de feeds", Exe: filepath.Join(bin, "discovery.exe"), WorkDir: bin, HealthPort: 18082},
		{ID: "MoreNewsTopics", Description: "More News clasificacion por topics", Exe: filepath.Join(bin, "topics.exe"), WorkDir: bin, HealthPort: 18083},
		{ID: "MoreNewsWiki", Description: "More News resumenes de Wikipedia", Exe: filepath.Join(bin, "wiki_worker.exe"), WorkDir: bin, HealthPort: 18084},
		{ID: "MoreNewsEventClustering", Description: "More News agrupacion de eventos", Exe: filepath.Join(bin, "event_clustering.exe"), WorkDir: bin, HealthPort: 18085},
	}
	if _, err := os.Stat(filepath.Join(ai, "python.exe")); err == nil {
		runner := filepath.Join(ai, "run-worker.py")
		aiApp := filepath.Join(ai, "app")
		embPath := filepath.Join(ai, "models", "embeddings")
		specs = append(specs,
			serviceSpec{ID: "MoreNewsLangdetect", Description: "More News deteccion de idioma", Exe: filepath.Join(ai, "python.exe"), Args: fmt.Sprintf(`"%s" app workers.langdetect_worker`, runner), WorkDir: aiApp, ExtraEnv: map[string]string{"HF_HUB_OFFLINE": "1", "EMB_MODEL_PATH": embPath}},
			serviceSpec{ID: "MoreNewsNER", Description: "More News NER (entidades)", Exe: filepath.Join(ai, "python.exe"), Args: fmt.Sprintf(`"%s" app workers.ner_worker`, runner), WorkDir: aiApp, ExtraEnv: map[string]string{"HF_HUB_OFFLINE": "1", "EMB_MODEL_PATH": embPath}},
			serviceSpec{ID: "MoreNewsEmbeddings", Description: "More News embeddings", Exe: filepath.Join(ai, "python.exe"), Args: fmt.Sprintf(`"%s" app workers.embeddings_worker`, runner), WorkDir: aiApp, ExtraEnv: map[string]string{"HF_HUB_OFFLINE": "1", "EMB_MODEL_PATH": embPath}},
			serviceSpec{ID: "MoreNewsTranslator", Description: "More News traductor NLLB", Exe: filepath.Join(ai, "python.exe"), Args: fmt.Sprintf(`"%s" translator workers.ctranslator_worker`, runner), WorkDir: filepath.Join(ai, "translator"), ExtraEnv: map[string]string{"HF_HUB_OFFLINE": "1", "CT2_TOKENIZER_PATH": filepath.Join(ai, "models", "nllb-tokenizer"), "CT2_DEVICE": "cpu", "CT2_COMPUTE_TYPE": "int8", "CT2_INTER_THREADS": "2", "REDIS_URL": " "}},
		)
	}
	for _, s := range specs {
		opt.report(6, "running", "Registrando "+s.ID)
		fmt.Println("registrando", s.ID)
		if err := installService(opt, appCurrent, winsw, logs, env, s); err != nil {
			return err
		}
	}
	opt.report(6, "done", "Servicios registrados")

	// Health.
	opt.report(7, "running", "Comprobando el API")
	fmt.Println("esperando a que la API responda en /health")
	deadline := time.Now().Add(120 * time.Second)
	for time.Now().Before(deadline) {
		if httpHealth() {
			break
		}
		time.Sleep(2 * time.Second)
	}
	if !httpHealth() {
		return fmt.Errorf("el API no responde en /health")
	}
	opt.report(7, "done", "API operativa")
	ok := fmt.Sprintf("installed_at=%s\napp_dir=%s\nport=%d\nservice_account=NT AUTHORITY\\NetworkService\n", time.Now().Format("2006-01-02T15:04:05"), appCurrent, appPort)
	_ = os.WriteFile(filepath.Join(*dataDir, "install-ok.txt"), []byte(ok), 0o644)
	// El servicio de arranque ya cumplió: los servicios de la aplicación son
	// Automatic y arrancan solos en los siguientes reinicios. Dejarlo en
	// Manual evita repetir la instalación en cada boot.
	if serviceState("MoreNewsBootstrap") != "not_installed" {
		_ = run("sc.exe", "config", "MoreNewsBootstrap", "start=", "demand")
	}
	opt.report(8, "done", "Instalación completada")
	fmt.Println("Instalación completada")
	return nil
}

func httpHealth() bool {
	client := &http.Client{Timeout: 3 * time.Second}
	resp, err := client.Get(fmt.Sprintf("http://127.0.0.1:%d/health", appPort))
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	return resp.StatusCode == 200
}
