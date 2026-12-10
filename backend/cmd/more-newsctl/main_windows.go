//go:build windows

// More News — motor de instalación y control para Windows.
//
// Sustituye a install.ps1/migrate.ps1/verify.ps1 en el flujo F2 del SDD 13.
// No invoca PowerShell: usa SCM, la API de procesos de Windows y psql.exe.
//
// Uso:
//
//	more-newsctl preflight [--app-dir DIR]
//	more-newsctl services list
//	more-newsctl services start|stop|restart NOMBRE
//	more-newsctl cleanup [--app-dir DIR] [--dry-run]
//	more-newsctl db reset --yes [--env-file F] [--schema F] [--seed F]
//	more-newsctl db apply [--env-file F] [--schema F] [--seed F]
//	more-newsctl verify [--app-dir DIR]
//	more-newsctl stage --payload DIR --version V [--app-dir DIR]
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

const defaultAppDir = `C:\Program Files\MoreNews`

// hiddenCmd evita que los procesos de consola (cmd, reg, sc, psql, WinSW)
// abran una ventana que parpadee sobre la UI.
func hiddenCmd(name string, args ...string) *exec.Cmd {
	cmd := exec.Command(name, args...)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: windows.CREATE_NO_WINDOW}
	return cmd
}

var serviceNames = []string{
	"MoreNewsPostgres", "MoreNewsServer", "MoreNewsIngestor", "MoreNewsScraper", "MoreNewsDiscovery",
	"MoreNewsTopics", "MoreNewsWiki", "MoreNewsEventClustering", "MoreNewsLangdetect", "MoreNewsNER",
	"MoreNewsEmbeddings", "MoreNewsTranslator", "MoreNewsTTS",
}

func main() {
	if len(os.Args) < 2 {
		usage()
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "preflight":
		err = cmdPreflight(os.Args[2:])
	case "services":
		err = cmdServices(os.Args[2:])
	case "cleanup":
		err = cmdCleanup(os.Args[2:])
	case "db":
		err = cmdDB(os.Args[2:])
	case "verify":
		err = cmdVerify(os.Args[2:])
	case "stage":
		err = cmdStage(os.Args[2:])
	case "install":
		err = cmdInstall(os.Args[2:])
	case "uninstall":
		err = cmdUninstall(os.Args[2:])
	case "version":
		fmt.Println("more-newsctl 0.1.0 (F2)")
	default:
		usage()
		err = fmt.Errorf("comando desconocido: %s", os.Args[1])
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "ERROR:", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, `more-newsctl — motor de instalación/control de More News

  preflight [--app-dir DIR]
  services list
  services start|stop|restart NOMBRE
  cleanup [--app-dir DIR] [--dry-run]
  db reset --yes [--env-file F] [--schema F] [--seed F]
  db apply [--env-file F] [--schema F] [--seed F]
  verify [--app-dir DIR]
  stage --payload DIR --version V [--app-dir DIR]
  install --payload DIR [--version V] [--fresh] [--app-dir DIR] [--data-dir DIR]
  uninstall [--keep-data] [--app-dir DIR]`)
}

func isAdmin() bool {
	return windows.GetCurrentProcessToken().IsElevated()
}

func portFree(port int) bool {
	l, err := net.Listen("tcp", fmt.Sprintf("127.0.0.1:%d", port))
	if err != nil {
		return false
	}
	l.Close()
	return true
}

func diskFreeMB(path string) (uint64, uint64, error) {
	p, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return 0, 0, err
	}
	var free, total, totalFree uint64
	if err := windows.GetDiskFreeSpaceEx(p, &free, &total, &totalFree); err != nil {
		return 0, 0, err
	}
	return free / (1024 * 1024), total / (1024 * 1024), nil
}

func cmdPreflight(args []string) error {
	fs := flag.NewFlagSet("preflight", flag.ContinueOnError)
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	if err := fs.Parse(args); err != nil {
		return err
	}
	ok := true
	fmt.Printf("Windows: %v (%s/%s)\n", runtime.GOOS == "windows", runtime.GOOS, runtime.GOARCH)
	fmt.Printf("Administrador: %v\n", isAdmin())
	if !isAdmin() {
		ok = false
	}
	for _, p := range []int{8080, 55432} {
		free := portFree(p)
		fmt.Printf("Puerto %d libre: %v\n", p, free)
		// 8080 puede estar ocupado por una instalación previa que se va a parar.
		if p == 55432 && !free {
			ok = false
		}
	}
	if free, total, err := diskFreeMB(`C:\`); err == nil {
		fmt.Printf("Disco C: %.1f GB libres de %.1f GB\n", float64(free)/1024, float64(total)/1024)
		if free < 6000 {
			fmt.Println("AVISO: menos de 6 GB libres")
			ok = false
		}
	}
	fmt.Printf("App dir: %s\n", *appDir)
	if !ok {
		return fmt.Errorf("preflight falló")
	}
	fmt.Println("Preflight OK")
	return nil
}

// --- SCM --------------------------------------------------------------------

func openSCM() (windows.Handle, error) {
	return windows.OpenSCManager(nil, nil,
		windows.SC_MANAGER_CONNECT|windows.SC_MANAGER_ENUMERATE_SERVICE)
}

func openService(scm windows.Handle, name string, access uint32) (windows.Handle, error) {
	p, err := windows.UTF16PtrFromString(name)
	if err != nil {
		return 0, err
	}
	return windows.OpenService(scm, p, access)
}

func serviceState(name string) string {
	scm, err := openSCM()
	if err != nil {
		return "unknown"
	}
	defer windows.CloseServiceHandle(scm)
	h, err := openService(scm, name, windows.SERVICE_QUERY_STATUS)
	if err != nil {
		if err == windows.ERROR_SERVICE_DOES_NOT_EXIST {
			return "not_installed"
		}
		return "unknown"
	}
	defer windows.CloseServiceHandle(h)
	var st windows.SERVICE_STATUS
	if err := windows.QueryServiceStatus(h, &st); err != nil {
		return "unknown"
	}
	switch st.CurrentState {
	case windows.SERVICE_STOPPED:
		return "stopped"
	case windows.SERVICE_START_PENDING:
		return "starting"
	case windows.SERVICE_STOP_PENDING:
		return "stopping"
	case windows.SERVICE_RUNNING:
		return "running"
	case windows.SERVICE_CONTINUE_PENDING:
		return "continuing"
	case windows.SERVICE_PAUSE_PENDING:
		return "pausing"
	case windows.SERVICE_PAUSED:
		return "paused"
	}
	return "unknown"
}

func actService(name, action string) (string, error) {
	scm, err := openSCM()
	if err != nil {
		return "", fmt.Errorf("SCM: %w", err)
	}
	defer windows.CloseServiceHandle(scm)
	const access = windows.SERVICE_START | windows.SERVICE_STOP |
		windows.SERVICE_QUERY_STATUS | windows.SERVICE_INTERROGATE
	h, err := openService(scm, name, access)
	if err != nil {
		return "", fmt.Errorf("abrir %s: %w", name, err)
	}
	defer windows.CloseServiceHandle(h)

	wait := func(want string) error {
		deadline := time.Now().Add(45 * time.Second)
		for time.Now().Before(deadline) {
			if serviceState(name) == want {
				return nil
			}
			time.Sleep(500 * time.Millisecond)
		}
		return fmt.Errorf("tiempo agotado esperando %s (estado %s)", want, serviceState(name))
	}
	start := func() error {
		if err := windows.StartService(h, 0, nil); err != nil && err != windows.ERROR_SERVICE_ALREADY_RUNNING {
			return err
		}
		return wait("running")
	}
	stop := func() error {
		var st windows.SERVICE_STATUS
		if err := windows.ControlService(h, windows.SERVICE_CONTROL_STOP, &st); err != nil && err != windows.ERROR_SERVICE_NOT_ACTIVE {
			return err
		}
		return wait("stopped")
	}
	switch action {
	case "start":
		if err := start(); err != nil {
			return serviceState(name), err
		}
		return "running", nil
	case "stop":
		if err := stop(); err != nil {
			return serviceState(name), err
		}
		return "stopped", nil
	case "restart":
		if err := stop(); err != nil {
			return serviceState(name), err
		}
		if err := start(); err != nil {
			return serviceState(name), err
		}
		return "running", nil
	}
	return serviceState(name), fmt.Errorf("acción no válida: %s", action)
}

func cmdServices(args []string) error {
	if len(args) == 0 {
		return fmt.Errorf("uso: more-newsctl services list|start|stop|restart NOMBRE")
	}
	switch args[0] {
	case "list":
		names := append([]string(nil), serviceNames...)
		sort.Strings(names)
		for _, n := range names {
			st := serviceState(n)
			if st == "not_installed" {
				continue
			}
			fmt.Printf("%-22s %s\n", n, st)
		}
		return nil
	case "start", "stop", "restart":
		if len(args) < 2 {
			return fmt.Errorf("falta el nombre del servicio (o 'all')")
		}
		if args[1] == "all" || args[1] == "todos" {
			names := append([]string(nil), serviceNames...)
			if args[0] == "stop" {
				for i, j := 0, len(names)-1; i < j; i, j = i+1, j-1 {
					names[i], names[j] = names[j], names[i]
				}
			}
			for _, n := range names {
				if serviceState(n) == "not_installed" {
					continue
				}
				st, err := actService(n, args[0])
				if err != nil {
					fmt.Printf("%s: error: %v\n", n, err)
					continue
				}
				fmt.Printf("%s: %s\n", n, st)
			}
			return nil
		}
		st, err := actService(args[1], args[0])
		if err != nil {
			return err
		}
		fmt.Printf("%s: %s\n", args[1], st)
		return nil
	}
	return fmt.Errorf("acción desconocida: %s", args[0])
}

// --- procesos ---------------------------------------------------------------

type processInfo struct {
	PID  uint32
	Path string
}

func listProcesses() ([]processInfo, error) {
	snap, err := windows.CreateToolhelp32Snapshot(windows.TH32CS_SNAPPROCESS, 0)
	if err != nil {
		return nil, err
	}
	defer windows.CloseHandle(snap)
	var pe windows.ProcessEntry32
	pe.Size = uint32(unsafe.Sizeof(pe))
	var out []processInfo
	if err := windows.Process32First(snap, &pe); err != nil {
		return nil, err
	}
	for {
		h, err := windows.OpenProcess(windows.PROCESS_QUERY_LIMITED_INFORMATION, false, pe.ProcessID)
		if err == nil {
			buf := make([]uint16, windows.MAX_PATH)
			size := uint32(len(buf))
			if err := windows.QueryFullProcessImageName(h, 0, &buf[0], &size); err == nil {
				out = append(out, processInfo{PID: pe.ProcessID, Path: windows.UTF16ToString(buf[:size])})
			}
			windows.CloseHandle(h)
		}
		if err := windows.Process32Next(snap, &pe); err != nil {
			break
		}
	}
	return out, nil
}

func cmdCleanup(args []string) error {
	fs := flag.NewFlagSet("cleanup", flag.ContinueOnError)
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	dry := fs.Bool("dry-run", false, "solo mostrar procesos")
	if err := fs.Parse(args); err != nil {
		return err
	}
	prefix := strings.ToLower(filepath.Clean(*appDir)) + `\`
	// El servicio de arranque vive bajo appDir\bootstrap y es el proceso padre
	// de more-newsctl; si se matara, el SCM daría la instalación por fallida.
	bootstrap := strings.ToLower(filepath.Join(filepath.Clean(*appDir), "bootstrap")) + `\`
	procs, err := listProcesses()
	if err != nil {
		return err
	}
	self := uint32(os.Getpid())
	killed := 0
	for _, p := range procs {
		lp := strings.ToLower(p.Path)
		if p.PID == self || !strings.HasPrefix(lp, prefix) || strings.HasPrefix(lp, bootstrap) {
			continue
		}
		fmt.Printf("proceso %s (PID %d)\n", p.Path, p.PID)
		if *dry {
			continue
		}
		h, err := windows.OpenProcess(windows.PROCESS_TERMINATE, false, p.PID)
		if err != nil {
			fmt.Printf("  no se pudo abrir: %v\n", err)
			continue
		}
		if err := windows.TerminateProcess(h, 1); err != nil {
			fmt.Printf("  no se pudo terminar: %v\n", err)
		} else {
			killed++
		}
		windows.CloseHandle(h)
	}
	fmt.Printf("Procesos terminados: %d\n", killed)
	return nil
}

// --- base de datos ----------------------------------------------------------

func readDBConfig(envFile string) (user, pass, host, port, db string, err error) {
	data, err := os.ReadFile(envFile)
	if err != nil {
		return "", "", "", "", "", err
	}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if !strings.HasPrefix(line, "DATABASE_URL=") {
			continue
		}
		raw := strings.TrimPrefix(line, "DATABASE_URL=")
		u, perr := url.Parse(raw)
		if perr != nil {
			return "", "", "", "", "", perr
		}
		p, _ := u.User.Password()
		return u.User.Username(), p, u.Hostname(), u.Port(), strings.TrimPrefix(u.Path, "/"), nil
	}
	return "", "", "", "", "", fmt.Errorf("DATABASE_URL no encontrada en %s", envFile)
}

func runPSQL(pgBin, user, pass, host, port, db string, args ...string) error {
	psql := filepath.Join(pgBin, "psql.exe")
	base := []string{"-h", host, "-p", port, "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1", "-q"}
	cmd := hiddenCmd(psql, append(base, args...)...)
	cmd.Env = append(os.Environ(), "PGPASSWORD="+pass, "PGCLIENTENCODING=UTF8")
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

// currentDir devuelve <app>\current si existe (instalación versionada).
func currentDir(appDir string) string {
	current := filepath.Join(appDir, "current")
	if _, err := os.Stat(current); err == nil {
		return current
	}
	return appDir
}

func cmdDB(args []string) error {
	if len(args) == 0 {
		return fmt.Errorf("uso: more-newsctl db reset|apply")
	}
	mode := args[0]
	fs := flag.NewFlagSet("db", flag.ContinueOnError)
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	envFile := fs.String("env-file", `C:\ProgramData\MoreNews\more-news.env`, "more-news.env")
	schema := fs.String("schema", "", "schema.sql")
	seed := fs.String("seed", "", "seed/core.sql")
	pgBin := fs.String("pg-bin", "", "carpeta de psql.exe")
	yes := fs.Bool("yes", false, "confirmar borrado de la base")
	if err := fs.Parse(args[1:]); err != nil {
		return err
	}
	if *schema == "" {
		*schema = filepath.Join(currentDir(*appDir), "database", "schema.sql")
	}
	if *seed == "" {
		*seed = filepath.Join(currentDir(*appDir), "database", "seed", "core.sql")
	}
	if *pgBin == "" {
		*pgBin = filepath.Join(currentDir(*appDir), "pgsql", "bin")
	}
	user, pass, host, port, db, err := readDBConfig(*envFile)
	if err != nil {
		return err
	}
	if mode == "reset" {
		if !*yes {
			return fmt.Errorf("db reset borra la base %s; repite con --yes", db)
		}
		drop := hiddenCmd(filepath.Join(*pgBin, "dropdb.exe"), "-h", host, "-p", port, "-U", user, "--if-exists", db)
		drop.Env = append(os.Environ(), "PGPASSWORD="+pass)
		drop.Stderr = os.Stderr
		_ = drop.Run()
		create := hiddenCmd(filepath.Join(*pgBin, "createdb.exe"), "-h", host, "-p", port, "-U", user, db)
		create.Env = append(os.Environ(), "PGPASSWORD="+pass)
		create.Stdout, create.Stderr = os.Stdout, os.Stderr
		if err := create.Run(); err != nil {
			return fmt.Errorf("createdb: %w", err)
		}
	}
	if mode != "reset" && mode != "apply" {
		return fmt.Errorf("modo desconocido: %s", mode)
	}
	if err := runPSQL(*pgBin, user, pass, host, port, db, "-f", *schema); err != nil {
		return fmt.Errorf("schema.sql: %w", err)
	}
	if err := runPSQL(*pgBin, user, pass, host, port, db, "-f", *seed); err != nil {
		return fmt.Errorf("seed/core.sql: %w", err)
	}
	fmt.Printf("Base %s preparada con %s\n", db, filepath.Base(*schema))
	return nil
}

// --- verificación -----------------------------------------------------------

func cmdVerify(args []string) error {
	fs := flag.NewFlagSet("verify", flag.ContinueOnError)
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	envFile := fs.String("env-file", `C:\ProgramData\MoreNews\more-news.env`, "more-news.env")
	jsonOut := fs.Bool("json", false, "salida JSON")
	if err := fs.Parse(args); err != nil {
		return err
	}
	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Get("http://127.0.0.1:8080/health")
	health := false
	if err == nil {
		health = resp.StatusCode == 200
		resp.Body.Close()
	}
	user, pass, host, port, db, dbErr := readDBConfig(*envFile)
	schemaVersion := ""
	if dbErr == nil {
		psql := hiddenCmd(filepath.Join(currentDir(*appDir), "pgsql", "bin", "psql.exe"),
			"-h", host, "-p", port, "-U", user, "-d", db, "-tA", "-c",
			"SELECT version FROM app.schema WHERE id")
		psql.Env = append(os.Environ(), "PGPASSWORD="+pass)
		out, _ := psql.Output()
		schemaVersion = strings.TrimSpace(string(out))
	}
	running := 0
	for _, n := range serviceNames {
		if serviceState(n) == "running" {
			running++
		}
	}
	if *jsonOut {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		return enc.Encode(map[string]any{
			"health": health, "schema_version": schemaVersion,
			"services_running": running, "database_error": fmt.Sprint(dbErr),
		})
	}
	fmt.Printf("health: %v\n", health)
	fmt.Printf("esquema: %q\n", schemaVersion)
	fmt.Printf("servicios en ejecución: %d\n", running)
	if !health || schemaVersion == "" {
		return fmt.Errorf("verificación falló")
	}
	fmt.Println("Verificación OK")
	return nil
}

// --- stage versionado -------------------------------------------------------

func copyTree(src, dst string) error {
	return copyTreeProgress(src, dst, nil)
}

// copyTreeProgress copia y avisa del avance cada pocos segundos.
func copyTreeProgress(src, dst string, progress func(done, total int64)) error {
	total, _ := treeSize(src)
	var done int64
	last := time.Now()
	notify := func(n int64) {
		done += n
		if progress == nil || time.Since(last) < 3*time.Second {
			return
		}
		last = time.Now()
		progress(done, total)
	}
	var walk func(string, string) error
	walk = func(from, to string) error {
		info, err := os.Stat(from)
		if err != nil {
			return err
		}
		if !info.IsDir() {
			if err := copyFile(from, to); err != nil {
				return err
			}
			notify(info.Size())
			return nil
		}
		if err := os.MkdirAll(to, 0o755); err != nil {
			return err
		}
		entries, err := os.ReadDir(from)
		if err != nil {
			return fmt.Errorf("leer %s: %w", from, err)
		}
		for _, entry := range entries {
			childFrom := filepath.Join(from, entry.Name())
			childTo := filepath.Join(to, entry.Name())
			fi, err := os.Stat(childFrom)
			if err != nil {
				continue
			}
			if fi.IsDir() {
				// No seguir enlaces dentro del payload: evita bucles y copias
				// fuera del árbol.
				if entry.Type()&os.ModeSymlink != 0 {
					continue
				}
				if err := walk(childFrom, childTo); err != nil {
					return err
				}
				continue
			}
			if err := copyFile(childFrom, childTo); err != nil {
				return fmt.Errorf("copiar %s: %w", childFrom, err)
			}
			notify(fi.Size())
		}
		return nil
	}
	return walk(src, dst)
}

// treeSize suma el tamaño de los archivos regulares del árbol.
func treeSize(root string) (int64, error) {
	var total int64
	info, err := os.Stat(root)
	if err != nil {
		return 0, err
	}
	if !info.IsDir() {
		return info.Size(), nil
	}
	entries, err := os.ReadDir(root)
	if err != nil {
		return 0, err
	}
	for _, entry := range entries {
		fi, err := os.Stat(filepath.Join(root, entry.Name()))
		if err != nil {
			continue
		}
		if fi.IsDir() {
			if entry.Type()&os.ModeSymlink != 0 {
				continue
			}
			sub, _ := treeSize(filepath.Join(root, entry.Name()))
			total += sub
			continue
		}
		total += fi.Size()
	}
	return total, nil
}

// --- desinstalación ---------------------------------------------------------

func deleteService(name string) {
	_, _ = actService(name, "stop")
	scm, err := openSCM()
	if err != nil {
		return
	}
	defer windows.CloseServiceHandle(scm)
	const serviceDelete = 0x00010000
	h, err := openService(scm, name, serviceDelete|windows.SERVICE_QUERY_STATUS)
	if err != nil {
		return
	}
	defer windows.CloseServiceHandle(h)
	_ = windows.DeleteService(h)
}

func cmdUninstall(args []string) error {
	fs := flag.NewFlagSet("uninstall", flag.ContinueOnError)
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	keepData := fs.Bool("keep-data", false, "conservar C:\\ProgramData\\MoreNews")
	keepApp := fs.Bool("keep-app", false, "no borrar el directorio de la aplicación (lo hace el MSI)")
	progressJSON := fs.Bool("progress-json", false, "emitir progreso JSON")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if !isAdmin() {
		return fmt.Errorf("se requiere administrador")
	}
	report := func(step int, state, message string) {
		if !*progressJSON {
			return
		}
		percent := step * 20
		if state == "running" {
			percent = (step - 1) * 20
		}
		b, _ := json.Marshal(map[string]any{
			"step": step, "state": state, "message": message, "percent": percent,
		})
		fmt.Println(string(b))
	}
	// Si el desinstalador vive dentro de --app-dir no puede borrar su propio
	// ejecutable: se copia a %TEMP% y se relanza desde allí.
	self, _ := os.Executable()
	appAbs, _ := filepath.Abs(*appDir)
	if !*keepApp && strings.HasPrefix(strings.ToLower(filepath.Clean(self)), strings.ToLower(appAbs)+`\`) {
		temp := filepath.Join(os.TempDir(), "more-newsctl-uninstall.exe")
		if err := copyFile(self, temp); err != nil {
			return fmt.Errorf("no se pudo preparar el desinstalador temporal: %w", err)
		}
		childArgs := []string{"uninstall", "--app-dir", *appDir}
		if *keepData {
			childArgs = append(childArgs, "--keep-data")
		}
		if *progressJSON {
			childArgs = append(childArgs, "--progress-json")
		}
		cmd := hiddenCmd(temp, childArgs...)
		cmd.Stdout, cmd.Stderr = os.Stdout, os.Stderr
		if err := cmd.Start(); err != nil {
			return err
		}
		fmt.Println("Desinstalación iniciada desde", temp)
		return nil
	}

	// 12 servicios + 4 partes, en el mismo orden que la ventana.
	uninstallServices := []string{
		"MoreNewsServer", "MoreNewsIngestor", "MoreNewsPostgres", "MoreNewsScraper",
		"MoreNewsDiscovery", "MoreNewsTopics", "MoreNewsWiki", "MoreNewsEventClustering",
		"MoreNewsLangdetect", "MoreNewsNER", "MoreNewsEmbeddings", "MoreNewsTranslator",
	}
	// Pausa breve para que se vea la lista completa antes de empezar.
	time.Sleep(800 * time.Millisecond)
	for i, n := range uninstallServices {
		report(i+1, "running", "Deteniendo "+n)
		fmt.Println("eliminando servicio", n)
		if serviceState(n) != "not_installed" {
			deleteService(n)
		}
		report(i+1, "done", "Eliminado "+n)
	}

	report(13, "running", "Eliminando la aplicación")
	// Servicios extra (p. ej. TTS de una instalación anterior).
	for _, n := range serviceNames {
		if serviceState(n) != "not_installed" {
			deleteService(n)
		}
	}
	// El servicio de arranque solo se usa en la primera instalación; si se
	// desinstala a mano, hay que quitarlo también para no dejar un servicio
	// apuntando a un binario inexistente.
	if serviceState("MoreNewsBootstrap") != "not_installed" {
		deleteService("MoreNewsBootstrap")
	}
	_ = cmdCleanup([]string{"--app-dir", *appDir})
	current := filepath.Join(*appDir, "current")
	if _, err := os.Lstat(current); err == nil {
		_ = os.Remove(current)
		_ = hiddenCmd("cmd.exe", "/c", "rmdir", current).Run()
	}
	if *keepApp {
		report(13, "done", "Aplicación detenida (los ficheros los elimina el MSI)")
	} else {
		_ = hiddenCmd("cmd.exe", "/c", "rmdir", "/s", "/q", *appDir).Run()
		report(13, "done", "Aplicación eliminada")
	}

	data := filepath.Join(os.Getenv("ProgramData"), "MoreNews")
	if !*keepData {
		report(14, "running", "Eliminando los datos y la base de datos")
		_ = hiddenCmd("cmd.exe", "/c", "rmdir", "/s", "/q", data).Run()
		report(14, "done", "Datos eliminados")
	} else {
		report(14, "done", "Datos conservados")
	}

	report(15, "running", "Quitando los accesos directos")
	removeShortcuts()
	report(15, "done", "Accesos directos eliminados")

	report(16, "running", "Quitando el registro de Windows")
	removeUninstallRegistry()
	report(16, "done", "Registro eliminado")

	fmt.Println("Desinstalación completada")
	return nil
}

func cmdStage(args []string) error {
	fs := flag.NewFlagSet("stage", flag.ContinueOnError)
	payload := fs.String("payload", "", "carpeta del payload")
	version := fs.String("version", "", "versión, p. ej. 1.0.0")
	appDir := fs.String("app-dir", defaultAppDir, "directorio de instalación")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *payload == "" || *version == "" {
		return fmt.Errorf("faltan --payload y --version")
	}
	if !isAdmin() {
		return fmt.Errorf("se requiere administrador")
	}
	versions := filepath.Join(*appDir, "versions")
	dst := filepath.Join(versions, *version)
	if err := os.MkdirAll(versions, 0o755); err != nil {
		return err
	}
	_ = os.RemoveAll(dst)
	if err := copyTree(*payload, dst); err != nil {
		return err
	}
	current := filepath.Join(*appDir, "current")
	if _, err := os.Lstat(current); err == nil {
		_ = os.Remove(current)
		if _, err := os.Lstat(current); err == nil {
			_ = hiddenCmd("cmd.exe", "/c", "rmdir", current).Run()
		}
	}
	if out, err := hiddenCmd("cmd.exe", "/c", "mklink", "/J", current, dst).CombinedOutput(); err != nil {
		return fmt.Errorf("mklink: %v: %s", err, out)
	}
	fmt.Printf("Versión %s preparada en %s\ncurrent -> %s\n", *version, dst, dst)
	return nil
}
