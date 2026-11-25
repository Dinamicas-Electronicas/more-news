# RSS2 — compila la ventana nativa del instalador (F3).
#
#   .\windows\setup\build.ps1 -Rss2Ctl ..\..\dist\windows\payload-desktop\bin\rss2ctl.exe
#
# Salida: dist\windows\setup\rss2-setup.exe + rss2ctl.exe + logo/icono.
param(
    [string]$OutDir = "",
    [string]$Rss2Ctl = "",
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

$exe = Join-Path $OutDir "rss2-setup.exe"
Push-Location $OutDir
try {
    & cl.exe /nologo /std:c++20 /utf-8 /EHsc /O2 /MT /DUNICODE /D_UNICODE `
        (Join-Path $PSScriptRoot "main.cpp") `
        /link /SUBSYSTEM:WINDOWS "/MANIFESTUAC:level='requireAdministrator' uiAccess='false'" `
        "/OUT:$exe" gdiplus.lib comctl32.lib shell32.lib ole32.lib shlwapi.lib advapi32.lib user32.lib gdi32.lib
    if ($LASTEXITCODE -ne 0) { throw "No se pudo compilar rss2-setup.exe" }
} finally {
    Pop-Location
}

$assets = Join-Path $Root "windows\assets"
Copy-Item (Join-Path $assets "rss2-logo.png") $OutDir -Force
Copy-Item (Join-Path $assets "rss2.ico") $OutDir -Force
if (-not $SkipCtl) {
    if (-not $Rss2Ctl) { $Rss2Ctl = Join-Path $Root "dist\windows\payload-desktop\bin\rss2ctl.exe" }
    if (-not (Test-Path $Rss2Ctl)) { throw "Falta rss2ctl.exe: $Rss2Ctl" }
    Copy-Item $Rss2Ctl $OutDir -Force
}

Write-Host "Instalador nativo: $exe"
Remove-Item (Join-Path $OutDir 'main.obj') -Force -ErrorAction SilentlyContinue
Get-ChildItem $OutDir | Select-Object Name, Length
