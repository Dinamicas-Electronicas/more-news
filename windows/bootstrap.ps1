# More News — descarga e instala los componentes del manifiesto.
#
# Uso (lo llama el instalador online):
#   bootstrap.ps1 -Manifest payload-manifest.json -Dest "C:\Program Files\MoreNews" \
#                 -Components core,pgsql,webview2,ai-base,translator
# Modo offline: -Offline -LocalDir D:\more-news-payload
param(
    [Parameter(Mandatory)][string]$Manifest,
    [Parameter(Mandatory)][string]$Dest,
    [string]$Components = "",
    [string]$BaseUrl = "",
    [string]$LocalDir = "",
    [string]$CacheDir = "",
    [switch]$Offline,
    # El instalador interactivo ya copió los scripts desde el stub; en modo
    # silencioso bootstrap no debe pisarlos con los del ZIP.
    [switch]$SkipScriptFiles
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if (-not (Test-Path -LiteralPath $Manifest)) { throw "No existe el manifiesto: $Manifest" }
if (-not (Test-Path -LiteralPath $Dest)) { New-Item -ItemType Directory -Force -Path $Dest | Out-Null }
if (-not $CacheDir) { $CacheDir = Join-Path $env:TEMP "more-news-cache" }
New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null

$tar = Join-Path $env:SystemRoot "System32\tar.exe"
if (-not (Test-Path -LiteralPath $tar)) { $tar = "tar.exe" }

$doc = Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json
if (-not $doc.components) { throw "El manifiesto no tiene componentes" }
if ($Offline -and -not $LocalDir) { throw "-Offline requiere -LocalDir con los ZIP" }

# Componentes seleccionados; por defecto los marcados default=true.
$available = @{}
foreach ($c in $doc.components) { $available[$c.id] = $c }
if ($Components) {
    $selected = @()
    foreach ($id in ($Components -split ',')) {
        $id = $id.Trim()
        if (-not $id) { continue }
        if (-not $available.ContainsKey($id)) { throw "Componente desconocido: $id" }
        $selected += $available[$id]
    }
} else {
    $selected = @($doc.components | Where-Object { $_.default -eq $true })
}
if (-not $selected) { throw "No hay componentes seleccionados" }

function Resolve-Source($component) {
    $file = Split-Path -Leaf ([string]$component.url)
    if ($Offline -or $LocalDir) {
        if (-not $LocalDir) { throw "-Offline requiere -LocalDir" }
        $path = Join-Path $LocalDir $file
        if (-not (Test-Path -LiteralPath $path)) { throw "Falta $path en -LocalDir" }
        return $path
    }
    if ($BaseUrl) { return ($BaseUrl.TrimEnd('/') + '/' + $file) }
    return [string]$component.url
}

function Download-File($url, $target) {
    $part = "$target.part"
    $curlArgs = @('-L', '--fail', '--retry', '3', '--retry-delay', '2', '-o', $part, $url)
    if ($url -match '^https?://') { $curlArgs = @('-L', '--fail', '--retry', '3', '--retry-delay', '2', '-C', '-', '-o', $part, $url) }
    & curl.exe @curlArgs
    if ($LASTEXITCODE -ne 0) {
        # Un archivo .part de un intento anterior puede impedir reanudar.
        Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
        & curl.exe -L --fail --retry 3 --retry-delay 2 -o $part $url
    }
    if ($LASTEXITCODE -ne 0) { throw "No se pudo descargar $url" }
    Move-Item -LiteralPath $part -Destination $target -Force
}

$total = $selected.Count
$index = 0
foreach ($c in $selected) {
    $index++
    $file = Split-Path -Leaf ([string]$c.url)
    $zip = Join-Path $CacheDir $file
    $mb = if ($c.size) { [math]::Round([double]$c.size / 1MB, 1) } else { '?' }
    Write-Host ("==> [{0}/{1}] {2} ({3} MB)" -f $index, $total, $c.title, $mb)

    try {
        if (Test-Path -LiteralPath $zip) {
            $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($hash -ne ([string]$c.sha256).ToLowerInvariant()) {
                Remove-Item -LiteralPath $zip -Force
            }
        }
        if (-not (Test-Path -LiteralPath $zip)) {
            $source = Resolve-Source $c
            if ((Test-Path -LiteralPath $source) -and $source -ne $zip) {
                Copy-Item -LiteralPath $source -Destination $zip -Force
            } else {
                Download-File $source $zip
            }
        }

        $actual = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne ([string]$c.sha256).ToLowerInvariant()) {
            Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
            throw "Checksum incorrecto para $file (esperado $($c.sha256), obtenido $actual)"
        }

        Write-Host "    extrayendo en $Dest"
        $tarArgs = @('-xf', $zip, '-C', $Dest)
        if ($SkipScriptFiles) {
            foreach ($name in @('install.ps1', 'seed-feeds.ps1', 'uninstall.ps1',
                                'verify.ps1', 'service-xml.ps1', 'run-install.ps1')) {
                $tarArgs += @('--exclude', $name)
            }
        }
        & $tar @tarArgs
        if ($LASTEXITCODE -ne 0) { throw "No se pudo extraer $file" }
    } catch {
        if ($c.required -eq $true) { throw }
        Write-Warning "Componente opcional $($c.id) omitido: $($_.Exception.Message)"
    }
}

# Comprobacion minima del resultado.
foreach ($required in @('bin\server.exe', 'pgsql\bin\postgres.exe')) {
    if (-not (Test-Path -LiteralPath (Join-Path $Dest $required))) {
        throw "Falta $required tras instalar los componentes"
    }
}
if ((Test-Path -LiteralPath (Join-Path $Dest 'ai\python.exe'))) {
    if (-not (Test-Path -LiteralPath (Join-Path $Dest 'ai\models\nllb-ct2\model.bin'))) {
        Write-Warning "Pack de IA sin traductor NLLB: la app funcionara sin traduccion"
    }
}

Write-Host "Componentes instalados en $Dest"
exit 0
