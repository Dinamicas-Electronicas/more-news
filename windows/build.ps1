# More News — construye el instalador Windows todo-en-uno.
#
#   powershell -ExecutionPolicy Bypass -File windows\build.ps1
#   powershell ... -File windows\build.ps1 -PgVersion 16.6 -SkipInstaller
#   powershell ... -File windows\build.ps1 -Msi -SkipInstaller   # solo MSI
#
# -Msi genera dist\windows\MoreNews-*.msi con WiX; -MsiNoStart no pide al SCM
# arrancar MoreNewsBootstrap durante la instalación (se inicializa al reiniciar).
# -SkipInstaller omite Inno Setup.
#
# Requisitos: Go 1.26+, Node 24+, Visual Studio Build Tools (nmake) e Inno Setup 6 o 7.
# Ver windows\README.md.

param(
    [string]$Version     = "1.3.1",
    [string]$PgVersion   = "16.6",
    [string]$PgSha256    = "",
    [string]$WinSWVersion = "2.12.0",
    [string]$WinSWSha256 = "b5066b7bbdfba1293e5d15cda3caaea88fbeab35bd5b38c41c913d492aadfc4f",
    [string]$WebViewCab = $env:MORENEWS_WEBVIEW2_CAB,
    [string]$WebViewSha256 = $env:MORENEWS_WEBVIEW2_SHA256,
    [string]$WebViewDir = $env:MORENEWS_WEBVIEW2_DIR,
    [string]$TranslationPayload,
    [bool]$WithAI        = $true,
    [switch]$WithTTS,
    [switch]$CoreOnly,
    [switch]$Msi,
    [switch]$MsiNoStart,
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$Root     = Resolve-Path (Join-Path $PSScriptRoot "..")
$PayloadName = if ($CoreOnly) { 'payload-core' } else { 'payload-desktop' }
if ($TranslationPayload) { $PayloadName += '-translation' }
$Payload  = Join-Path $Root "dist\windows\$PayloadName"
$PgDir    = Join-Path $Payload "pgsql"
$BinDir   = Join-Path $Payload "bin"
$Work     = Join-Path $Root "dist\windows\work"

function Step([string]$m) { Write-Host "`n== $m" -ForegroundColor Cyan }

function Assert-FileHash([string]$Path, [string]$Sha256) {
    if (-not $Sha256) { return }
    $h = (Get-FileHash -Algorithm SHA256 -Path $Path).Hash.ToLowerInvariant()
    if ($h -ne $Sha256.ToLowerInvariant()) {
        throw "Checksum incorrecto para $Path`n  esperado: $Sha256`n  obtenido: $h"
    }
}

function Expand-PostgreSQL([string]$Archive, [string]$Destination) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $target = [IO.Path]::GetFullPath($Destination).TrimEnd('\') + '\'
    $inputZip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        foreach ($entry in $inputZip.Entries) {
            if ($entry.FullName -notmatch '^pgsql/(?<path>(?:bin|lib|share|include|doc)/.+)$' -or -not $entry.Name) { continue }
            $path = [IO.Path]::GetFullPath((Join-Path $target $Matches['path']))
            if (-not $path.StartsWith($target, [StringComparison]::OrdinalIgnoreCase)) {
                throw "Ruta no válida en el paquete PostgreSQL: $($entry.FullName)"
            }
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path)) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $path, $false)
        }
    } finally {
        $inputZip.Dispose()
    }
    if (-not (Test-Path -LiteralPath (Join-Path $target 'bin/postgres.exe'))) {
        throw 'El archivo no contiene los binarios esperados de PostgreSQL.'
    }
}

if ($WithTTS -and -not $WithAI) { throw "WithTTS requiere WithAI." }
if ($TranslationPayload -and $WithTTS) { throw 'TranslationPayload es una variante sin motores de voz.' }
if ($TranslationPayload -and -not (Test-Path -LiteralPath (Join-Path $TranslationPayload 'TRANSLATION_ONLY'))) {
    throw 'TranslationPayload debe generarse con windows/build-translation.ps1.'
}
$hasWebViewDir = -not [string]::IsNullOrWhiteSpace($WebViewDir)
$hasWebViewCab = -not [string]::IsNullOrWhiteSpace($WebViewCab)
if ($hasWebViewDir -and $hasWebViewCab) {
    throw 'Indica -WebViewCab/-WebViewSha256 o -WebViewDir, no ambos.'
}
if (-not $CoreOnly -and -not ($hasWebViewDir -or ($hasWebViewCab -and $WebViewSha256 -match '^[a-fA-F0-9]{64}$'))) {
    throw 'Para construir More News Desktop indica -WebViewCab y -WebViewSha256 (runtime fijo) o -WebViewDir (runtime instalado). Usa -CoreOnly solo para validar el núcleo.'
}
# Get-Command puede devolver varias entradas (runner con dos Node en PATH):
# .Source de un array se une con espacios y & falla. Se toma la primera.
$npm = (Get-Command npm.cmd -CommandType Application | Select-Object -First 1).Source
$go = (Get-Command go.exe -CommandType Application | Select-Object -First 1).Source

New-Item -ItemType Directory -Force -Path $Payload, $BinDir, $Work | Out-Null
# Icono de la aplicacion (accesos directos y desinstalador).
$iconSrc = Join-Path $PSScriptRoot 'assets\more-news.ico'
if (Test-Path -LiteralPath $iconSrc) { Copy-Item -LiteralPath $iconSrc -Destination $Payload -Force }

# Payload reutilizado entre builds: no dejar un AI pack viejo si ahora se pide
# el nucleo, ni un marcador de TTS que registraria el servicio sin paquetes.
if (-not $WithAI) {
    $staleAi = Join-Path $Payload "ai"
    if (Test-Path $staleAi) { Remove-Item $staleAi -Recurse -Force }
} elseif (-not $WithTTS) {
    Remove-Item (Join-Path $Payload "ai\TTS_INSTALLED") -Force -ErrorAction SilentlyContinue
}

# --- 1) frontend embebido ----------------------------------------------------
Step "Compilando el frontend"
Push-Location (Join-Path $Root "frontend")
try {
    & $npm ci
    if ($LASTEXITCODE -ne 0) { throw "npm install/ci fallo" }
    & $npm run build
    if ($LASTEXITCODE -ne 0) { throw "npm run build fallo" }
} finally { Pop-Location }

$WebDist = Join-Path $Root "backend\internal\webui\dist"
if (-not (Test-Path (Join-Path $Root "frontend\dist\index.html"))) {
    throw "El frontend no genero dist\index.html"
}
if (Test-Path $WebDist) { Remove-Item $WebDist -Recurse -Force }
Copy-Item (Join-Path $Root "frontend\dist") $WebDist -Recurse

# --- 2) binarios Go (con la SPA dentro) -------------------------------------
Step "Compilando binarios Go para Windows"
Push-Location (Join-Path $Root "backend")
try {
    foreach ($cmd in @("server", "scraper", "discovery", "topics", "related", "event_clustering", "wiki_worker", "sanitize", "entityscan")) {
        $out = Join-Path $BinDir "$cmd.exe"
        Write-Host "   $cmd.exe"
        & $go build -tags webui -trimpath -ldflags "-s -w" -o $out "./cmd/$cmd"
        if ($LASTEXITCODE -ne 0) { throw "go build $cmd fallo" }
    }
} finally { Pop-Location }

Push-Location (Join-Path $Root "rss-ingestor-go")
try {
    & $go build -trimpath -ldflags "-s -w" -o (Join-Path $BinDir "rss-ingestor.exe") .
    if ($LASTEXITCODE -ne 0) { throw "go build rss-ingestor fallo" }
} finally { Pop-Location }

# Motor de instalación/control (F2): sin PowerShell.
Push-Location (Join-Path $Root "backend")
try {
    & $go build -trimpath -ldflags "-s -w" -o (Join-Path $BinDir "more-newsctl.exe") "./cmd/more-newsctl"
    if ($LASTEXITCODE -ne 0) { throw "go build more-newsctl fallo" }
} finally { Pop-Location }

# Ventana nativa del instalador (F3).
$setupBuild = Join-Path $PSScriptRoot "setup\build.ps1"
if (Test-Path $setupBuild) {
    Step "Compilando la ventana del instalador"
    & $setupBuild -OutDir (Join-Path $Root "dist\windows\setup") -MoreNewsCtl (Join-Path $BinDir "more-newsctl.exe")
    if ($LASTEXITCODE -ne 0) { throw "build del instalador nativo fallo" }
}

# --- 2b) WinSW: wrapper de servicios ----------------------------------------
# Un .exe normal no se puede registrar con New-Service (error 1053: no
# implementa el protocolo del SCM). WinSW lo envuelve, reinicia al fallar y
# rota los logs. Se empaqueta en el payload para que el instalador sea offline.
Step "Preparando WinSW $WinSWVersion"
$WinSWPath = Join-Path $BinDir "winsw.exe"
$VendorWinSW = Join-Path $PSScriptRoot "vendor\winsw.exe"
if ((Test-Path $VendorWinSW) -and -not (Test-Path $WinSWPath)) {
    Write-Host "   usando WinSW vendorizado (windows\vendor\winsw.exe)"
    Copy-Item $VendorWinSW $WinSWPath -Force
}
if (-not (Test-Path $WinSWPath)) {
    $winswUrl = "https://github.com/winsw/winsw/releases/download/v$WinSWVersion/WinSW.NET461.exe"
    Write-Host "   Descargando $winswUrl"
    Invoke-WebRequest -Uri $winswUrl -OutFile $WinSWPath -UseBasicParsing
}
Assert-FileHash $WinSWPath $WinSWSha256

# --- 3) PostgreSQL portable --------------------------------------------------
Step "Preparando PostgreSQL $PgVersion"
if (-not (Test-Path (Join-Path $PgDir "bin\postgres.exe"))) {
    $zip = Join-Path $Work "pgsql.zip"
    if (-not (Test-Path $zip)) {
        $url = "https://get.enterprisedb.com/postgresql/postgresql-$PgVersion-1-windows-x64-binaries.zip"
        Write-Host "   Descargando $url"
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    }
    Assert-FileHash $zip $PgSha256
    if (Test-Path -LiteralPath $PgDir) { throw "Ya existe un paquete incompleto en $PgDir." }
    $pgStage = Join-Path $Work ('pgsql-' + [Guid]::NewGuid().ToString('N'))
    Expand-PostgreSQL $zip $pgStage
    Move-Item -LiteralPath $pgStage -Destination $PgDir
}

# --- 4) pgvector compilado con MSVC -----------------------------------------
Step "Compilando pgvector"
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "No se encontro vswhere (instala Visual Studio Build Tools)" }
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) { throw "No hay toolchain C++ instalado" }
Import-Module (Join-Path $vsPath "Common7\Tools\Microsoft.VisualStudio.DevShell.dll")
Enter-VsDevShell -VsInstallPath $vsPath -SkipAutomaticLocation -DevCmdArguments "-arch=x64" | Out-Null

$PgVectorDir = Join-Path $Work "pgvector"
$VendorPgVector = Join-Path $PSScriptRoot "vendor\pgvector"
if (Test-Path $VendorPgVector) {
    if (-not (Test-Path $PgVectorDir)) {
        Write-Host "   usando pgvector vendorizado (windows\vendor\pgvector)"
        Copy-Item $VendorPgVector $PgVectorDir -Recurse
    }
} elseif (-not (Test-Path $PgVectorDir)) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        throw "Falta git (necesario para clonar pgvector)"
    }
    git clone --branch v0.8.7 --depth 1 https://github.com/pgvector/pgvector.git $PgVectorDir
}
$env:PGROOT = $PgDir
Push-Location $PgVectorDir
try {
    nmake /F Makefile.win
    if ($LASTEXITCODE -ne 0) { throw "nmake pgvector fallo" }
    nmake /F Makefile.win install
    if ($LASTEXITCODE -ne 0) { throw "nmake install pgvector fallo" }
} finally { Pop-Location }

# Sin vector.control/vector.dll la migracion 00 (CREATE EXTENSION vector)
# aborta y el instalador se queda a medias. Mejor fallar en el build.
if (-not (Test-Path (Join-Path $PgDir "share\extension\vector.control"))) {
    throw "pgvector no copio vector.control a $PgDir\share\extension"
}
if (-not (Test-Path (Join-Path $PgDir "lib\vector.dll"))) {
    throw "pgvector no copio vector.dll a $PgDir\lib"
}

if (-not $CoreOnly) {
    Step "Compilando la ventana More News y preparando WebView2"
    $desktopArgs = @{ Payload = $Payload; Work = $Work }
    if ($hasWebViewDir) { $desktopArgs.RuntimeDir = $WebViewDir }
    else { $desktopArgs.RuntimeCab = $WebViewCab; $desktopArgs.RuntimeSha256 = $WebViewSha256 }
    & (Join-Path $PSScriptRoot 'desktop\build.ps1') @desktopArgs
}

# --- 4b) AI pack (Python embeddable + modelos) -------------------------------
if ($TranslationPayload) {
    Step 'Incluyendo el paquete local de traducción'
    $translationTarget = Join-Path $Payload 'ai'
    New-Item -ItemType Directory -Path $translationTarget -Force | Out-Null
    Get-ChildItem -LiteralPath $TranslationPayload -Force |
        Copy-Item -Destination $translationTarget -Recurse -Force
} elseif ($WithAI) {
    Step "Construyendo AI pack (langdetect, NER, embeddings, traductor)"
    & (Join-Path $PSScriptRoot "build-ai.ps1") -Payload $Payload -WithTTS:$WithTTS
    if ($LASTEXITCODE -ne 0) { throw "AI pack fallo" }
} else {
    Step "AI pack omitido (-WithAI:`$false)"
}

# El equipo de destino no necesita tener instalado Visual Studio ni su runtime.
Step 'Incluyendo las DLL redistribuibles de MSVC'
if (-not $env:VCToolsRedistDir) { throw 'Visual Studio no proporcionó VCToolsRedistDir.' }
$redistX64 = Join-Path $env:VCToolsRedistDir 'x64'
$crtFolders = @(Get-ChildItem -LiteralPath $redistX64 -Directory | Where-Object Name -Match '^Microsoft\.VC\d+\.(CRT|OpenMP)$')
if (-not ($crtFolders.Name -match '\.CRT$')) { throw 'Faltan las DLL redistribuibles x64 de MSVC.' }
$runtimeTargets = @(Join-Path $PgDir 'bin')
if ($WithAI -or $TranslationPayload) { $runtimeTargets += (Join-Path $Payload 'ai') }
foreach ($target in $runtimeTargets) {
    foreach ($folder in $crtFolders) {
        foreach ($dll in Get-ChildItem -LiteralPath $folder.FullName -File -Filter '*.dll') {
            $targetDll = Join-Path $target $dll.Name
            $current = Get-Item -LiteralPath $targetDll -ErrorAction SilentlyContinue
            if (-not $current -or $current.VersionInfo.FileVersionRaw -lt $dll.VersionInfo.FileVersionRaw) {
                Copy-Item -LiteralPath $dll.FullName -Destination $targetDll -Force
            }
        }
    }
}

# --- 5) ficheros del instalador ---------------------------------------------
Step "Copiando esquema monolítico y scripts"
$DbDst = Join-Path $Payload "database"
if (Test-Path $DbDst) { Remove-Item $DbDst -Recurse -Force }
Copy-Item (Join-Path $Root "database") $DbDst -Recurse

foreach ($script in @("install.ps1", "uninstall.ps1", "seed-feeds.ps1", "verify.ps1", "service-xml.ps1")) {
    Copy-Item (Join-Path $PSScriptRoot $script) $Payload
}
Copy-Item (Join-Path $Root "feeds.csv")        $Payload
Copy-Item (Join-Path $Root "entity_config.json") $Payload
Copy-Item (Join-Path $Root "LICENSE")          $Payload
Copy-Item (Join-Path $Root "NOTICE")           $Payload

if ($CoreOnly) {
    @"
[InternetShortcut]
URL=http://127.0.0.1:8080
"@ | Set-Content -Path (Join-Path $Payload "MoreNews.url") -Encoding ascii
}

# --- 6) instalador ------------------------------------------------------------
if ($Msi) {
    Step "Compilando el instalador MSI"
    & (Join-Path $PSScriptRoot "build-msi.ps1") -Payload $Payload -Version $Version `
        -OutDir (Join-Path $Root "dist\windows") -NoStart:$MsiNoStart
    if ($LASTEXITCODE -ne 0) { throw "El instalador MSI falló" }
}

if ($SkipInstaller) {
    Step "Payload listo en $Payload (sin Inno Setup)"
    exit 0
}

Step "Compilando el instalador con Inno Setup"
# Inno Setup 7 es la version recomendada y es compatible con los scripts de la
# version 6; se acepta cualquiera de las dos (64 o 32 bits).
$isccCandidates = @(
    (Join-Path $env:ProgramFiles "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 7\ISCC.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
)
$iscc = $isccCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $iscc) {
    $iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue | Select-Object -First 1).Source
}
if (-not $iscc) { throw "No se encontro ISCC.exe (instala Inno Setup 7 o 6)" }
Write-Host "   ISCC: $iscc"

$defines = @("/DAppVersion=$Version", "/DPayloadFolder=$Payload")
if ($CoreOnly) { $defines += '/DCoreBuild' }
& $iscc @defines (Join-Path $PSScriptRoot "installer.iss")
if ($LASTEXITCODE -ne 0) { throw "Inno Setup fallo" }

Write-Host "`nInstalador generado en $Root\dist\windows" -ForegroundColor Green
