# SPDX-License-Identifier: MIT
param(
    [Parameter(Mandatory)][string]$Payload,
    [Parameter(Mandatory)][string]$Work,
    # CAB de WebView2 *fixed version* (Microsoft) y su SHA-256.
    [string]$RuntimeCab,
    [ValidatePattern('^[a-fA-F0-9]{64}$')][string]$RuntimeSha256,
    # Alternativa a la CAB: carpeta de un runtime WebView2 ya instalado
    # (p. ej. C:\Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.33).
    # Se verifica igualmente la firma Microsoft y la arquitectura x64.
    [string]$RuntimeDir
)

$ErrorActionPreference = 'Stop'

$hasCab = -not [string]::IsNullOrWhiteSpace($RuntimeCab)
$hasDir = -not [string]::IsNullOrWhiteSpace($RuntimeDir)
if ($hasCab -eq $hasDir) {
    throw 'Indica -RuntimeCab y -RuntimeSha256, o bien -RuntimeDir (exactamente una opción).'
}
if ($hasCab -and -not $RuntimeSha256) {
    throw '-RuntimeCab requiere -RuntimeSha256.'
}
if ($hasDir -and -not (Test-Path -LiteralPath $RuntimeDir)) {
    throw "No existe el runtime WebView2: $RuntimeDir"
}
$sdkVersion = '1.0.4370.26'
$sdkUrl = "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$sdkVersion/microsoft.web.webview2.$sdkVersion.nupkg"
$sdkArchive = Join-Path $Work "webview2-sdk-$sdkVersion.zip"
if (-not (Test-Path -LiteralPath $sdkArchive)) {
    Invoke-WebRequest -Uri $sdkUrl -OutFile $sdkArchive -UseBasicParsing
}

$runtimeArchive = $null
if ($hasCab) {
    if ($RuntimeCab -match '^https://') {
        $runtimeArchive = Join-Path $Work "webview2-$($RuntimeSha256.ToLowerInvariant()).cab"
        if (-not (Test-Path -LiteralPath $runtimeArchive)) {
            Invoke-WebRequest -Uri $RuntimeCab -OutFile $runtimeArchive -UseBasicParsing
        }
    } else {
        $runtimeArchive = (Resolve-Path -LiteralPath $RuntimeCab).Path
    }
    # Get-FileHash devuelve mayusculas y los ficheros SHA256SUMS suelen venir en
    # minusculas: comparar sin normalizar rechazaria un hash correcto.
    $actualSha256 = (Get-FileHash -LiteralPath $runtimeArchive -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualSha256 -ne $RuntimeSha256.ToLowerInvariant()) {
        throw "El SHA-256 de la CAB de WebView2 no coincide (esperado $($RuntimeSha256.ToLowerInvariant()), obtenido $actualSha256)."
    }
}

$stage = Join-Path $Work ('desktop-' + [Guid]::NewGuid().ToString('N'))
$sdk = Join-Path $stage 'sdk'
$runtimeStage = Join-Path $stage 'runtime'
New-Item -ItemType Directory -Path $stage, $runtimeStage | Out-Null
try {
    Expand-Archive -LiteralPath $sdkArchive -DestinationPath $sdk
    if ($hasCab) {
        & "$env:SystemRoot\System32\expand.exe" $runtimeArchive '-F:*' $runtimeStage | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo expandir la CAB de WebView2.' }
        $runtimeRoot = $runtimeStage
    } else {
        $runtimeRoot = (Resolve-Path -LiteralPath $RuntimeDir).Path
    }

    $runtime = @(Get-ChildItem -LiteralPath $runtimeRoot -Recurse -Filter 'msedgewebview2.exe')
    if ($runtime.Count -ne 1) { throw 'La CAB debe contener un único runtime WebView2 fijo.' }
    $signature = Get-AuthenticodeSignature -LiteralPath $runtime[0].FullName
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?:^|, )O=Microsoft Corporation(?:,|$)') {
        throw 'No se pudo verificar la firma Microsoft del runtime WebView2.'
    }
    $stream = [IO.File]::OpenRead($runtime[0].FullName)
    try {
        $header = [IO.BinaryReader]::new($stream)
        $stream.Position = 0x3c
        $stream.Position = $header.ReadUInt32() + 4
        if ($header.ReadUInt16() -ne 0x8664) { throw 'La CAB de WebView2 debe ser x64.' }
    } finally {
        $stream.Dispose()
    }

    $include = Join-Path $sdk 'build\native\include'
    $loader = Join-Path $sdk 'build\native\x64\WebView2LoaderStatic.lib'
    $exe = Join-Path $Payload 'MoreNews.exe'

    # Icono de la aplicacion (barra de tareas, escritorio y Alt+Tab).
    $icon = Join-Path $PSScriptRoot '..\assets\more-news.ico'
    if (-not (Test-Path -LiteralPath $icon)) { throw "Falta el icono $icon" }
    $rc = (Get-Command rc.exe -ErrorAction SilentlyContinue).Source
    if (-not $rc) {
        $rc = Get-ChildItem 'C:\Program Files (x86)\Windows Kits\10\bin' -Recurse -Filter rc.exe -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\' } | Select-Object -First 1 -ExpandProperty FullName
    }
    if (-not $rc) { throw 'No se encontro rc.exe (Windows SDK)' }
    $rcFile = Join-Path $stage 'more-news.rc'
    $res = Join-Path $stage 'more-news.res'
    Set-Content -LiteralPath $rcFile -Encoding ASCII -Value ('1 ICON "{0}"' -f (Resolve-Path -LiteralPath $icon).Path.Replace('\', '\\'))
    & $rc /nologo /fo $res $rcFile
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar el icono de More News.' }

    Push-Location $stage
    try {
        & cl.exe /nologo /std:c++20 /utf-8 /EHsc /O2 /MT /DUNICODE /D_UNICODE "/I$include" `
            (Join-Path $PSScriptRoot 'main.cpp') $res $loader /link /SUBSYSTEM:WINDOWS "/OUT:$exe" `
            user32.lib gdi32.lib ole32.lib shell32.lib advapi32.lib version.lib shlwapi.lib winhttp.lib uuid.lib
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar MoreNews.exe.' }
    } finally {
        Pop-Location
    }

    $runtimeDestination = Join-Path $Payload 'webview2'
    if (Test-Path -LiteralPath $runtimeDestination) {
        $resolvedPayload = (Resolve-Path -LiteralPath $Payload).Path
        $resolvedRuntime = (Resolve-Path -LiteralPath $runtimeDestination).Path
        if ($resolvedRuntime -ne (Join-Path $resolvedPayload 'webview2') -or
            (Get-Item -LiteralPath $runtimeDestination).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
            throw 'La ruta de WebView2 en el payload no es segura para reemplazar.'
        }
        Remove-Item -LiteralPath $resolvedRuntime -Recurse -Force
    }
    Copy-Item -LiteralPath $runtime[0].DirectoryName -Destination $runtimeDestination -Recurse
} finally {
    $resolvedWork = (Resolve-Path -LiteralPath $Work).Path
    $resolvedStage = (Resolve-Path -LiteralPath $stage).Path
    if ((Split-Path -Parent $resolvedStage) -eq $resolvedWork) {
        Remove-Item -LiteralPath $resolvedStage -Recurse -Force
    }
}
