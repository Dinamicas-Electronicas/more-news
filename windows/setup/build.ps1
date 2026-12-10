# More News — compila la ventana nativa del instalador (F3).
#
#   .\windows\setup\build.ps1 -MoreNewsCtl ..\..\dist\windows\payload-desktop\bin\more-newsctl.exe
#
# Salida: dist\windows\setup\more-news-setup.exe + more-newsctl.exe + logo/icono.
param(
    [string]$OutDir = "",
    [string]$MoreNewsCtl = "",
    [switch]$SkipCtl
)

$ErrorActionPreference = 'Stop'
$Root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
if (-not $OutDir) { $OutDir = Join-Path $Root "dist\windows\setup" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($vsPath) {
        Import-Module (Join-Path $vsPath "Common7\Tools\Microsoft.VisualStudio.DevShell.dll")
        Enter-VsDevShell -VsInstallPath $vsPath -SkipAutomaticLocation -DevCmdArguments "-arch=x64" | Out-Null
    }
}

$exe = Join-Path $OutDir "more-news-setup.exe"
$res = Join-Path $OutDir "setup.res"
Push-Location $PSScriptRoot
try {
    & rc.exe /nologo /fo "$res" "setup.rc"
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar setup.rc (icono/manifiesto)" }
} finally {
    Pop-Location
}

Push-Location $OutDir
try {
    & cl.exe /nologo /std:c++20 /utf-8 /EHsc /O2 /MT /DUNICODE /D_UNICODE `
        (Join-Path $PSScriptRoot "main.cpp") "$res" `
        /link /SUBSYSTEM:WINDOWS "/OUT:$exe" `
        gdiplus.lib comctl32.lib shell32.lib ole32.lib shlwapi.lib advapi32.lib user32.lib gdi32.lib
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar more-news-setup.exe" }
} finally {
    Pop-Location
}

$assets = Join-Path $Root "windows\assets"
foreach ($name in @("more-news-logo.png", "more-news.ico")) {
    $dst = Join-Path $OutDir $name
    try {
        Copy-Item (Join-Path $assets $name) $dst -Force -ErrorAction Stop
    } catch {
        # Un instalador anterior puede tener el logo abierto; si ya existe, vale.
        if (-not (Test-Path $dst)) { throw }
        Write-Warning "No se pudo actualizar $name (en uso); se usa el existente."
    }
}
if (-not $SkipCtl) {
    if (-not $MoreNewsCtl) { $MoreNewsCtl = Join-Path $Root "dist\windows\payload-desktop\bin\more-newsctl.exe" }
    if (-not (Test-Path $MoreNewsCtl)) { throw "Falta more-newsctl.exe: $MoreNewsCtl" }
    Copy-Item $MoreNewsCtl $OutDir -Force
}

Write-Host "Instalador nativo: $exe"
Remove-Item (Join-Path $OutDir 'main.obj') -Force -ErrorAction SilentlyContinue
Remove-Item $res -Force -ErrorAction SilentlyContinue
Get-ChildItem $OutDir | Select-Object Name, Length
