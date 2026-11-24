# RSS2 — empaqueta componentes y genera el instalador online.
#
#   .\windows\build-online.ps1 -Version 1.0.0 -BaseUrl https://.../releases/1.0.0
#   .\windows\build-online.ps1 -Version 1.0.0 -BaseUrl http://127.0.0.1:8899  # prueba local
#
# Requiere un payload ya construido (windows\build.ps1) e Inno Setup 6 o 7.
param(
    [string]$Version = "1.0.0",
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
    throw 'Indica -BaseUrl con la URL pública de los componentes (p. ej. https://mi-cdn/rss2/1.0.0).'
}
$ComponentsDir = Join-Path $OutDir "components"
$StubDir = Join-Path $OutDir "stub"
New-Item -ItemType Directory -Force -Path $ComponentsDir, $StubDir | Out-Null

$tar = Join-Path $env:SystemRoot "System32\tar.exe"
if (-not (Test-Path $tar)) { throw "Falta $tar" }

function New-ComponentZip {
    param([string]$Id, [string[]]$Paths, [string[]]$Exclude = @())
    $zip = Join-Path $ComponentsDir ("rss2-$Version-$Id.zip")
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

function Add-Component {
    param([string]$Id, [string]$Title, [string[]]$Paths, [string[]]$Exclude = @(),
          [bool]$Required = $false, [bool]$Default = $true, [int]$Order = 0)
    $zip = New-ComponentZip -Id $Id -Paths $Paths -Exclude $Exclude
    if (-not $zip) { Write-Host "   (omitido) ${Id}: no hay ficheros"; return $null }
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    $size = (Get-Item -LiteralPath $zip).Length
    $file = Split-Path -Leaf $zip
    $url = if ($BaseUrl) { $BaseUrl.TrimEnd('/') + '/' + $file } else { $file }
    Write-Host ("   {0,-12} {1,7:N1} MB" -f $Id, ($size / 1MB))
    return [ordered]@{
        id       = $Id
        title    = $Title
        url      = $url
        sha256   = $hash
        size     = $size
        required = $Required
        default  = $Default
        order    = $Order
    }
}

Write-Host "==> Empaquetando componentes desde $Payload"
$components = @()
$components += Add-Component -Id "core" -Title "Núcleo: binarios, SPA, scripts y feeds" -Order 1 -Required $true `
    -Paths @("RSS2.exe", "bin", "init-db", "install.ps1", "migrate.ps1", "seed-feeds.ps1",
              "uninstall.ps1", "verify.ps1", "service-xml.ps1", "feeds.csv", "entity_config.json",
              "LICENSE", "NOTICE")
$components += Add-Component -Id "pgsql" -Title "PostgreSQL 16 portable + pgvector" -Order 2 -Required $true `
    -Paths @("pgsql")
$components += Add-Component -Id "webview2" -Title "Runtime WebView2 privado" -Order 3 -Required $true `
    -Paths @("webview2")
$components += Add-Component -Id "ai-base" -Title "IA base: Python, langdetect, NER, embeddings" -Order 4 `
    -Paths @("ai") -Exclude @("ai/translator", "ai/models/nllb-ct2", "ai/models/nllb-tokenizer",
                              "ai/TTS_INSTALLED", "ai/models/chatterbox", "ai/models/openvoice",
                              "ai/models/melo", "ai/models/nltk", "ai/wheels")
$components += Add-Component -Id "translator" -Title "Traductor NLLB-200 (CTranslate2 int8)" -Order 5 `
    -Paths @("ai/translator", "ai/models/nllb-ct2", "ai/models/nllb-tokenizer")
$ttsPaths = @("ai/TTS_INSTALLED", "ai/models/chatterbox", "ai/models/openvoice", "ai/models/melo", "ai/models/nltk", "ai/models/hf")
if (Test-Path (Join-Path $Payload "ai\TTS_INSTALLED")) {
    $components += Add-Component -Id "tts" -Title "TTS: MeloTTS, OpenVoice y Chatterbox" -Order 6 `
        -Default $false -Paths $ttsPaths
} else {
    Write-Host "   (omitido) tts: el payload no tiene ai\TTS_INSTALLED"
}

$manifest = [ordered]@{
    schema       = 1
    app          = "rss2"
    version      = $Version
    generated_at = (Get-Date).ToString("s")
    components   = $components
}
$manifestPath = Join-Path $ComponentsDir "payload-manifest.json"
$json = $manifest | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($manifestPath, $json, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "==> Manifiesto: $manifestPath"

# Stub: scripts + manifiesto (Inno solo copia esto).
Get-ChildItem -LiteralPath $StubDir -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
foreach ($f in @("install.ps1", "migrate.ps1", "seed-feeds.ps1", "uninstall.ps1", "verify.ps1",
                 "service-xml.ps1", "bootstrap.ps1")) {
    Copy-Item (Join-Path $PSScriptRoot $f) $StubDir -Force
}
Copy-Item $manifestPath $StubDir -Force
foreach ($f in @("LICENSE", "NOTICE")) {
    $src = Join-Path $Root $f
    if (Test-Path $src) { Copy-Item $src $StubDir -Force }
}

if ($SkipInstaller) {
    Write-Host "Stub y componentes listos en $OutDir (sin Inno Setup)"
    exit 0
}

Write-Host "==> Compilando instalador online con Inno Setup"
$isccCandidates = @(
    (Join-Path $env:ProgramFiles "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
    (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe"),
    (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe")
)
$iscc = $isccCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $iscc) { $iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue).Source }
if (-not $iscc) { throw "No se encontro ISCC.exe (instala Inno Setup 7 o 6)" }
Write-Host "   ISCC: $iscc"

& $iscc "/DAppVersion=$Version" "/DStubFolder=$StubDir" (Join-Path $PSScriptRoot "installer-online.iss")
if ($LASTEXITCODE -ne 0) { throw "Inno Setup fallo" }

Write-Host "`nInstalador online generado en $OutDir" -ForegroundColor Green
Get-ChildItem (Join-Path $OutDir "RSS2-Setup-Online-*.exe") | Select-Object Name, Length
