# More News - empaqueta componentes y genera el instalador online.
#
#   .\windows\build-online.ps1 -Version 1.3.1 -BaseUrl https://.../releases/1.0.0
#   .\windows\build-online.ps1 -Version 1.3.1 -BaseUrl http://127.0.0.1:8899  # prueba local
#
# Requiere un payload ya construido (windows\build.ps1) e Inno Setup 6 o 7.
param(
    [string]$Version = "1.3.1",
    [string]$Payload = "",
    [string]$BaseUrl = "",
    [string]$OutDir = "",
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'
$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
if (-not $Payload) { $Payload = Join-Path $Root "dist\windows\payload-desktop" }
if (-not (Test-Path (Join-Path $Payload "bin\server.exe"))) { throw "Payload incompleto: $Payload" }
if (-not $OutDir) { $OutDir = Join-Path $Root "dist\windows" }
if (-not $BaseUrl -and -not $SkipInstaller) {
    throw 'Indica -BaseUrl con la URL publica de los componentes (p. ej. https://mi-cdn/more-news/1.0.0).'
}
$ComponentsDir = Join-Path $OutDir "components"
$StubDir       = Join-Path $OutDir "stub"
$BuildDir      = Join-Path $OutDir "build"
New-Item -ItemType Directory -Force -Path $ComponentsDir, $StubDir, $BuildDir | Out-Null
# Recursos del instalador (icono, cabeceras y texto explicativo).
$assetsSrc = Join-Path $PSScriptRoot "assets"
if (Test-Path $assetsSrc) {
    New-Item -ItemType Directory -Force -Path (Join-Path $BuildDir 'assets') | Out-Null
    Copy-Item (Join-Path $assetsSrc '*') (Join-Path $BuildDir 'assets') -Recurse -Force
}

$tar = Join-Path $env:SystemRoot "System32\tar.exe"
if (-not (Test-Path $tar)) { throw "Falta $tar" }
Add-Type -AssemblyName System.IO.Compression.FileSystem

$script:FileRows = New-Object System.Collections.Generic.List[string]
$script:FileRows.Add('componente,ruta,bytes,mb')

function New-ComponentZip {
    param([string]$Id, [string[]]$Paths, [string[]]$Exclude = @())
    $zip = Join-Path $ComponentsDir "more-news-$Version-$Id.zip"
    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
    $existing = @($Paths | Where-Object { Test-Path -LiteralPath (Join-Path $Payload $_) })
    if (-not $existing) { return $null }
    $arguments = @('--options', 'zip:compression=store')
    foreach ($e in $Exclude) { $arguments += @('--exclude', $e) }
    $arguments += @('-a', '-cf', $zip, '-C', $Payload) + $existing
    & $tar @arguments
    if ($LASTEXITCODE -ne 0) { throw "tar fallo empaquetando $Id" }
    return $zip
}

function Measure-Component {
    param([string]$Id, [string]$Zip)
    $sum = [int64]0
    $files = 0
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($entry in $archive.Entries) {
            if (-not $entry.Name) { continue }   # directorios
            $sum += $entry.Length
            $files++
            $script:FileRows.Add(('{0},"{1}",{2},{3}' -f $Id, $entry.FullName.Replace('"', '""'), $entry.Length, [math]::Round($entry.Length / 1MB, 3)))
        }
    } finally {
        $archive.Dispose()
    }
    return [pscustomobject]@{ Installed = $sum; Files = $files }
}

function Add-Component {
    param([string]$Id, [string]$Title, [string[]]$Paths, [string[]]$Exclude = @(),
          [bool]$Required = $false, [bool]$Default = $true, [int]$Order = 0)
    $zip = New-ComponentZip -Id $Id -Paths $Paths -Exclude $Exclude
    if (-not $zip) { Write-Host "   (omitido) ${Id}: no hay ficheros"; return $null }
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    $size = (Get-Item -LiteralPath $zip).Length
    $stats = Measure-Component -Id $Id -Zip $zip
    $file = Split-Path -Leaf $zip
    $url = if ($BaseUrl) { $BaseUrl.TrimEnd('/') + '/' + $file } else { $file }
    Write-Host ("   {0,-12} {1,7:N1} MB descarga   {2,7:N1} MB instalado   {3,6} ficheros" -f `
        $Id, ($size / 1MB), ($stats.Installed / 1MB), $stats.Files)
    return [ordered]@{
        id             = $Id
        title          = $Title
        url            = $url
        sha256         = $hash
        size           = $size
        installed_size = $stats.Installed
        files          = $stats.Files
        required       = $Required
        default        = $Default
        order          = $Order
    }
}

function Mb([int64]$Bytes) { return [math]::Round($Bytes / 1MB, 0) }

Write-Host "==> Empaquetando componentes desde $Payload"
# Los scripts del instalador son la fuente de verdad: build.ps1 los copia al
# payload y aqui se refrescan para que el ZIP "core" no lleve una version vieja
# (por ejemplo, install.ps1 sin -ProgressFile).
foreach ($f in @("install.ps1", "seed-feeds.ps1", "uninstall.ps1",
                 "verify.ps1", "service-xml.ps1", "bootstrap.ps1", "run-install.ps1")) {
    $src = Join-Path $PSScriptRoot $f
    if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $Payload -Force }
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'assets\more-news.ico') -Destination $Payload -Force
$components = @()
$components += Add-Component -Id "core" -Title "Nucleo: binarios, SPA, scripts y feeds" -Order 1 -Required $true `
    -Paths @("MoreNews.exe", "bin", "database", "install.ps1", "seed-feeds.ps1",
              "uninstall.ps1", "verify.ps1", "service-xml.ps1", "run-install.ps1",
              "feeds.csv", "entity_config.json", "more-news.ico", "LICENSE", "NOTICE")
$components += Add-Component -Id "pgsql" -Title "PostgreSQL 16 portable + pgvector" -Order 2 -Required $true `
    -Paths @("pgsql")
$components += Add-Component -Id "webview2" -Title "Runtime WebView2 privado (ventana de escritorio)" -Order 3 -Required $true `
    -Paths @("webview2")
$components += Add-Component -Id "ai-base" -Title "IA base: Python, langdetect, NER y embeddings" -Order 4 `
    -Paths @("ai") -Exclude @("ai/translator", "ai/models/nllb-ct2", "ai/models/nllb-tokenizer",
                              "ai/TTS_INSTALLED", "ai/models/chatterbox", "ai/models/openvoice",
                              "ai/models/melo", "ai/models/nltk", "ai/wheels")
$components += Add-Component -Id "translator" -Title "Traductor NLLB-200 (CTranslate2 int8)" -Order 5 `
    -Paths @("ai/translator", "ai/models/nllb-ct2", "ai/models/nllb-tokenizer")
$ttsPaths = @("ai/TTS_INSTALLED", "ai/models/chatterbox", "ai/models/openvoice", "ai/models/melo", "ai/models/nltk", "ai/models/hf")
if (Test-Path (Join-Path $Payload "ai\TTS_INSTALLED")) {
    $components += Add-Component -Id "tts" -Title "TTS: MeloTTS, OpenVoice y Chatterbox (experimental)" -Order 6 -Default $false -Paths $ttsPaths
} else {
    Write-Host "   (omitido) tts: el payload no tiene ai\TTS_INSTALLED"
}

$components = @($components | Where-Object { $_ })

$manifest = [ordered]@{
    schema       = 1
    app          = "more-news"
    version      = $Version
    generated_at = (Get-Date).ToString("s")
    components   = $components
}
$manifestPath = Join-Path $ComponentsDir "payload-manifest.json"
$json = $manifest | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($manifestPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "==> Manifiesto: $manifestPath"

# Inventario completo: un renglon por fichero dentro de cada componente.
$filesCsv = Join-Path $ComponentsDir "payload-files.csv"
[System.IO.File]::WriteAllLines($filesCsv, $script:FileRows, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "==> Inventario de ficheros: $filesCsv ($($script:FileRows.Count - 1) ficheros)"

# --- Genera las secciones del .iss a partir de los componentes --------------
$byId = @{}
foreach ($c in $components) { $byId[$c.id] = $c }
function Get-Comp([string]$Id) { return $byId[$Id] }

$desc = @{}
if ($byId['ai-base']) {
    $c = $byId['ai-base']
    $desc['ai'] = ('IA base: deteccion de idioma, NER y embeddings ({0} MB de descarga, {1} MB instalados)' -f (Mb $c.size), (Mb $c.installed_size))
}
if ($byId['translator']) {
    $c = $byId['translator']
    $desc['translator'] = ('Traductor NLLB-200, 200 idiomas ({0} MB de descarga, {1} MB instalados)' -f (Mb $c.size), (Mb $c.installed_size))
}

$compLines = @('; Generado por windows\build-online.ps1 - no editar a mano.', '', '[Components]')
if ($desc['ai'])        { $compLines += ('Name: "ai"; Description: "{0}"; Types: full' -f $desc['ai']) }
if ($desc['translator']) { $compLines += ('Name: "translator"; Description: "{0}"; Types: full' -f $desc['translator']) }
if ($byId['tts']) {
    $c = $byId['tts']
    $compLines += ('Name: "tts"; Description: "Noticiario por voz, experimental ({0} MB de descarga, {1} MB instalados)"; Types: custom' -f (Mb $c.size), (Mb $c.installed_size))
}
$compLines | Set-Content -LiteralPath (Join-Path $BuildDir 'components-section.iss') -Encoding ASCII

$extract = @{
    'core'       = 'ExtractCore'
    'pgsql'      = 'ExtractPgsql'
    'webview2'   = 'ExtractWebView2'
    'ai-base'    = 'ExtractAIBase'
    'translator' = 'ExtractTranslator'
    'tts'        = 'ExtractTTS'
}
$filesLines = @('; Generado por windows\build-online.ps1 - no editar a mano.')
foreach ($c in $components) {
    $filesLines += ('Source: "{{tmp}}\{0}"; DestDir: "{{app}}"; Flags: external extractarchive recursesubdirs ignoreversion; Check: {1}' -f (Split-Path -Leaf $c.url), $extract[$c.id])
}
$filesLines | Set-Content -LiteralPath (Join-Path $BuildDir 'components-files.iss') -Encoding ASCII

$codeLines = @('// Generado por windows\build-online.ps1 - no editar a mano.',
               'const',
               ('  CompCount = {0};' -f $components.Count),
               '',
               'var')
$n = $components.Count - 1
$codeLines += ('  CompId: array[0..{0}] of String;' -f $n)
$codeLines += ('  CompFile: array[0..{0}] of String;' -f $n)
$codeLines += ('  CompUrl: array[0..{0}] of String;' -f $n)
$codeLines += ('  CompSha: array[0..{0}] of String;' -f $n)
$codeLines += ('  CompBytes: array[0..{0}] of Int64;' -f $n)
$codeLines += ('  CompInstalled: array[0..{0}] of Int64;' -f $n)
$codeLines += ('  CompTitle: array[0..{0}] of String;' -f $n)
$codeLines += '', 'procedure InitComponents;', 'begin'
for ($i = 0; $i -lt $components.Count; $i++) {
    $c = $components[$i]
    $codeLines += ("  CompId[{0}] := '{1}';" -f $i, $c.id)
    $codeLines += ("  CompFile[{0}] := '{1}';" -f $i, (Split-Path -Leaf $c.url))
    $codeLines += ("  CompUrl[{0}] := '{1}';" -f $i, $c.url.Replace("'", "''"))
    $codeLines += ("  CompSha[{0}] := '{1}';" -f $i, $c.sha256)
    $codeLines += ("  CompBytes[{0}] := {1};" -f $i, $c.size)
    $codeLines += ("  CompInstalled[{0}] := {1};" -f $i, $c.installed_size)
    $codeLines += ("  CompTitle[{0}] := '{1}';" -f $i, $c.title.Replace("'", "''"))
}
$codeLines += 'end;'
$codeLines | Set-Content -LiteralPath (Join-Path $BuildDir 'components-code.iss') -Encoding UTF8
Write-Host "==> Incluye generados en $BuildDir"

# Stub: scripts + manifiesto (Inno solo copia esto).
Get-ChildItem -LiteralPath $StubDir -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
foreach ($f in @("install.ps1", "seed-feeds.ps1", "uninstall.ps1", "verify.ps1",
                 "service-xml.ps1", "bootstrap.ps1", "run-install.ps1")) {
    Copy-Item (Join-Path $PSScriptRoot $f) $StubDir -Force
}
Copy-Item $manifestPath $StubDir -Force
foreach ($f in @("LICENSE", "NOTICE")) {
    $src = Join-Path $Root $f
    if (Test-Path $src) { Copy-Item $src $StubDir -Force }
}

if ($SkipInstaller) {
    Write-Host "Stub, componentes e inventario listos en $OutDir (sin Inno Setup)"
    exit 0
}

Write-Host "==> Compilando instalador online con Inno Setup"
$isccCandidates = @(
    (Join-Path $env:ProgramFiles "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 7\ISCC.exe"),
    (Join-Path $env:LOCALAPPDATA "Programs\Inno Setup 6\ISCC.exe")
)
$iscc = $isccCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $iscc) { $iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue).Source }
if (-not $iscc) { throw "No se encontro ISCC.exe (instala Inno Setup 7 o 6)" }
Write-Host "   ISCC: $iscc"

$installedTotal = [int64]0
foreach ($c in $components) { $installedTotal += [int64]$c.installed_size }
# Espacio libre a exigir: aplicacion instalada + ~1,5 GB de base de datos nueva.
$extraDisk = $installedTotal + 1500000000

$template = Get-Content -LiteralPath (Join-Path $PSScriptRoot "installer-online.iss") -Raw -Encoding UTF8
# La ruta de salida puede tener espacios: se escribe literal en el .iss en vez
# de pasarla como macro /D (ISCC la partiria como argumentos).
$template = $template.Replace('{#OutDir}', $OutDir)
$template = $template.Replace('{#ExtraDiskSpace}', [string]$extraDisk)
[System.IO.File]::WriteAllText((Join-Path $BuildDir "installer-online.iss"), $template, (New-Object System.Text.UTF8Encoding($true)))

$isccArgs = @(
    "/DAppVersion=$Version",
    "/DStubFolder=$StubDir",
    (Join-Path $BuildDir "installer-online.iss")
)
& $iscc @isccArgs
if ($LASTEXITCODE -ne 0) { throw "Inno Setup fallo" }

Write-Host "`nInstalador online generado en $OutDir" -ForegroundColor Green
Get-ChildItem (Join-Path $OutDir "MoreNews-Setup-Online-*.exe") | Select-Object Name, Length
