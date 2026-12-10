# More News — instalador de un solo fichero (online).
#
#   .\windows\setup\build-single.ps1 -MoreNewsCtl .\dist\windows\payload-desktop\bin\more-newsctl.exe
#
# Genera dist\windows\single\MoreNews-Setup-<version>.exe, sin ficheros al lado:
# el motor more-newsctl y el logo se extraen de los recursos al arrancar.
param(
    [string]$OutDir = "",
    [string]$MoreNewsCtl = "",
    [string]$Version = "1.0.0"
)

$ErrorActionPreference = 'Stop'
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
if (-not $OutDir) { $OutDir = Join-Path $Root "dist\windows\single" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

if (-not $MoreNewsCtl) { $MoreNewsCtl = Join-Path $Root "dist\windows\payload-desktop\bin\more-newsctl.exe" }
if (-not (Test-Path -LiteralPath $MoreNewsCtl)) { throw "Falta more-newsctl.exe: $MoreNewsCtl" }
$logo = Join-Path $Root "windows\assets\more-news-logo.png"
$icon = Join-Path $Root "windows\assets\more-news.ico"
if (-not (Test-Path -LiteralPath $logo)) { throw "Falta el logo: $logo" }
if (-not (Test-Path -LiteralPath $icon)) { throw "Falta el icono: $icon" }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($vsPath) {
        Import-Module (Join-Path $vsPath "Common7\Tools\Microsoft.VisualStudio.DevShell.dll")
        Enter-VsDevShell -VsInstallPath $vsPath -SkipAutomaticLocation -DevCmdArguments "-arch=x64" | Out-Null
    }
}

$setupRes = Join-Path $OutDir "setup.res"
$payloadRes = Join-Path $OutDir "payload.res"
$payloadRc = Join-Path $OutDir "payload.rc"
$exe = Join-Path $OutDir "MoreNews-Setup-$Version.exe"

# Icono, manifiesto UAC y version info.
Push-Location $PSScriptRoot
try {
    & rc.exe /nologo /fo "$setupRes" "setup.rc"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar setup.rc" }
} finally {
    Pop-Location
}

# Motor y logo embebidos (ID 2 y 3, RCDATA).
$ctlPath = (Resolve-Path -LiteralPath $MoreNewsCtl).Path.Replace('\', '\\')
$logoPath = (Resolve-Path -LiteralPath $logo).Path.Replace('\', '\\')
Set-Content -LiteralPath $payloadRc -Encoding ASCII -Value @(
    "2 RCDATA `"$ctlPath`""
    "3 RCDATA `"$logoPath`""
)
Push-Location $OutDir
try {
    & rc.exe /nologo /fo "$payloadRes" "payload.rc"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar payload.rc" }
} finally {
    Pop-Location
}

Push-Location $OutDir
try {
    & cl.exe /nologo /std:c++20 /utf-8 /EHsc /O2 /MT /DUNICODE /D_UNICODE `
        (Join-Path $PSScriptRoot "main.cpp") "$setupRes" "$payloadRes" `
        /link /SUBSYSTEM:WINDOWS "/OUT:$exe" `
        gdiplus.lib comctl32.lib shell32.lib ole32.lib shlwapi.lib advapi32.lib user32.lib gdi32.lib
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar $exe" }
} finally {
    Pop-Location
}

Remove-Item (Join-Path $OutDir 'main.obj') -Force -ErrorAction SilentlyContinue
Remove-Item $setupRes, $payloadRes, $payloadRc -Force -ErrorAction SilentlyContinue

Write-Host "Instalador único: $exe"
Get-Item $exe | Select-Object Name, Length, LastWriteTime
