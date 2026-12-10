# More News — prepara y comprueba el entorno de build en Windows 11.
#
#   powershell -ExecutionPolicy Bypass -File .\preparar-entorno.ps1
#   powershell -ExecutionPolicy Bypass -File .\preparar-entorno.ps1 -Instalar
#
# Sin -Instalar solo comprueba. Con -Instalar usa winget para poner lo que
# falte (Go, Node, Git, Inno Setup y Visual Studio Build Tools con VCTools).

param(
    [switch]$Instalar
)

$ErrorActionPreference = "Continue"

$script:Faltan = 0

function Write-OK([string]$msg)   { Write-Host ("  OK      " + $msg) -ForegroundColor Green }
function Write-Bad([string]$msg)  { Write-Host ("  FALTA   " + $msg) -ForegroundColor Red; $script:Faltan++ }
function Write-Info([string]$msg) { Write-Host ("  INFO    " + $msg) -ForegroundColor DarkGray }

function Refresh-Path {
    $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
    $user    = [Environment]::GetEnvironmentVariable("Path", "User")
    $env:Path = "$machine;$user"
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal -ArgumentList $id
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-GoVersion {
    if (-not (Get-Command go -ErrorAction SilentlyContinue)) { return $null }
    $out = (& go version) 2>$null
    if ($out -match 'go([0-9]+\.[0-9]+)') { return [version]$Matches[1] }
    return $null
}

function Get-NodeVersion {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return $null }
    $out = (& node --version) 2>$null
    if ($out -match 'v?([0-9]+\.[0-9]+\.[0-9]+)') { return [version]$Matches[1] }
    return $null
}

function Get-InnoPath {
    $cmd = Get-Command iscc.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        (Join-Path $env:ProgramFiles "Inno Setup 7\ISCC.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
        (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
        (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
        # winget instala Inno Setup en el perfil del usuario si no hay
        # elevación completa durante el despliegue.
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 7\ISCC.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
    )
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    return $null
}

function Get-VsPath {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) { return $null }
    $path = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath) 2>$null
    if ($path) { return ($path | Select-Object -First 1) }
    return $null
}

function Get-FreeGB {
    try {
        $d = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
        return [math]::Round($d.FreeSpace / 1GB, 1)
    } catch { return $null }
}

function Test-Internet([string]$targetHost) {
    try {
        $r = Invoke-WebRequest -Uri "https://$targetHost/" -Method Head -TimeoutSec 10 -UseBasicParsing
        return ($r.StatusCode -ge 200)
    } catch {
        # Un 403/404 también demuestra que hay salida a Internet.
        if ($_.Exception.Response) { return $true }
        return $false
    }
}

Refresh-Path

Write-Host ""
Write-Host "== Comprobando el entorno de build de More News" -ForegroundColor Cyan

$admin = Test-Admin
if ($admin) { Write-OK "ejecutando como administrador" } else { Write-Info "no es administrador (solo hace falta para -Instalar)" }

$go = Get-GoVersion
if ($go -and $go -ge [version]"1.26") { Write-OK "Go $go" } else { Write-Bad "Go 1.26+ (detectado: $go)" }

$node = Get-NodeVersion
if ($node -and $node -ge [version]"24.0") { Write-OK "Node $node" } else { Write-Bad "Node 24+ (detectado: $node)" }

if (Get-Command npm -ErrorAction SilentlyContinue) { Write-OK "npm" } else { Write-Bad "npm" }
if (Get-Command git -ErrorAction SilentlyContinue) { Write-OK "git" } else { Write-Bad "git" }

$inno = Get-InnoPath
if ($inno) { Write-OK "Inno Setup: $inno" } else { Write-Bad "Inno Setup 7 o 6 (iscc.exe)" }

$vs = Get-VsPath
if ($vs) { Write-OK "Visual Studio Build Tools (VCTools): $vs" } else { Write-Bad "Visual Studio Build Tools con workload VCTools" }

$winget = Get-Command winget.exe -ErrorAction SilentlyContinue
if ($winget) { Write-OK "winget" } else { Write-Info "winget no disponible; instala las herramientas a mano" }

$free = Get-FreeGB
if ($null -ne $free) {
    if ($free -ge 20) { Write-OK "espacio libre en C: $free GB" } else { Write-Bad "espacio libre en C: $free GB (se necesitan >= 20 GB)" }
}

if (Test-Internet "get.enterprisedb.com") { Write-OK "Internet (get.enterprisedb.com)" } else { Write-Bad "Internet hacia get.enterprisedb.com (descarga de PostgreSQL)" }
if (Test-Internet "github.com") { Write-OK "Internet (github.com)" } else { Write-Info "sin acceso a github.com (el build usa WinSW/pgvector vendorizados, puede funcionar)" }

# --- instalación -------------------------------------------------------------
if ($Instalar) {
    if (-not $admin) {
        Write-Host ""
        Write-Host "Para instalar abre PowerShell como administrador y repite con -Instalar." -ForegroundColor Yellow
        exit 1
    }
    if (-not $winget) {
        Write-Host ""
        Write-Host "No hay winget: instala Go, Node, Git, Inno Setup 7 (o 6) y VS Build Tools (VCTools) manualmente." -ForegroundColor Yellow
        exit 1
    }

    Write-Host ""
    Write-Host "== Instalando lo que falta con winget (puede tardar)" -ForegroundColor Cyan

    function Install-Winget([string]$id, [string[]]$extra = @()) {
        Write-Host "   winget install $id $($extra -join ' ')"
        $wingetArgs = @("install", "--id", $id, "-e", "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity") + $extra
        & winget @wingetArgs
        if ($LASTEXITCODE -ne 0) {
            Write-Host "   AVISO: winget devolvio $LASTEXITCODE para $id" -ForegroundColor Yellow
        }
    }

    if (-not ($go -and $go -ge [version]"1.26")) { Install-Winget "GoLang.Go" }
    if (-not ($node -and $node -ge [version]"24.0")) { Install-Winget "OpenJS.NodeJS.LTS" }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Install-Winget "Git.Git" }
    if (-not (Get-InnoPath)) { Install-Winget "JRSoftware.InnoSetup.7" }
    if (-not (Get-VsPath)) {
        Install-Winget "Microsoft.VisualStudio.2022.BuildTools" `
            @("--override", "--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended")
    }

    Refresh-Path
    Write-Host ""
    Write-Host "Cierra y abre una consola NUEVA y vuelve a ejecutar este script sin -Instalar." -ForegroundColor Yellow
    Write-Host "Si se instalo Visual Studio Build Tools, puede pedir reiniciar el equipo." -ForegroundColor Yellow
    exit 0
}

Write-Host ""
if ($script:Faltan -eq 0) {
    Write-Host "TODO LISTO. Siguiente paso:" -ForegroundColor Green
    Write-Host "  powershell -ExecutionPolicy Bypass -File .\windows\build.ps1 -Version 1.0.0 -WithAI:`$false"
    exit 0
}

$pendiente = if ($script:Faltan -eq 1) { "Falta 1 cosa" } else { "Faltan $($script:Faltan) cosas" }
Write-Host ("{0}. Ejecuta de nuevo con -Instalar:" -f $pendiente) -ForegroundColor Yellow
Write-Host "  powershell -ExecutionPolicy Bypass -File .\preparar-entorno.ps1 -Instalar"
exit 1
