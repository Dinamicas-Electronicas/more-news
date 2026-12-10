# More News — genera el instalador MSI (WiX 5/6) a partir de un payload ya construido.
#
#   powershell -ExecutionPolicy Bypass -File windows\build-msi.ps1 `
#       -Payload dist\windows\payload-core -Version 1.3.1
#
# El MSI es 100 % declarativo: solo copia ficheros, crea accesos directos y
# registra el servicio MoreNewsBootstrap. Ese servicio ejecuta bin\more-newsctl.exe la
# primera vez para inicializar PostgreSQL, el esquema y los servicios.
# Requiere .NET SDK 8+ (para instalar el CLI de WiX con dotnet tool).
param(
    [Parameter(Mandatory = $true)][string]$Payload,
    [string]$Version = "1.3.1",
    [string]$OutDir = "",
    [string]$WixVersion = "6.0.2",
    # Si se indica, el MSI no pide al SCM arrancar MoreNewsBootstrap: la
    # inicialización ocurre en el siguiente arranque del equipo.
    [switch]$NoStart
)

$ErrorActionPreference = "Stop"
$Root = Resolve-Path (Join-Path $PSScriptRoot "..")
if (-not $OutDir) { $OutDir = Join-Path $Root "dist\windows" }
$Payload = (Resolve-Path -LiteralPath $Payload).Path
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Step([string]$m) { Write-Host "`n== $m" -ForegroundColor Cyan }

if (-not (Test-Path -LiteralPath (Join-Path $Payload "bin\server.exe"))) {
    throw "Payload incompleto: falta bin\server.exe en $Payload"
}
if (-not (Test-Path -LiteralPath (Join-Path $Payload "bin\more-newsctl.exe"))) {
    throw "Payload incompleto: falta bin\more-newsctl.exe en $Payload (lo compila build.ps1)"
}
if (-not (Test-Path -LiteralPath (Join-Path $Payload "bin\winsw.exe"))) {
    throw "Payload incompleto: falta bin\winsw.exe en $Payload"
}

# ProductVersion de MSI solo admite X.Y.Z; el sufijo -rc1 se descarta.
$msiVersion = ($Version -split '[-+]')[0]
if ($msiVersion -notmatch '^\d+\.\d+\.\d+$') {
    throw "La versión para MSI debe ser X.Y.Z (recibido: $Version)."
}

$launcher = "MoreNews.url"
$flavor = "Core"
if (Test-Path -LiteralPath (Join-Path $Payload "MoreNews.exe")) {
    $launcher = "MoreNews.exe"
    $flavor = "Desktop"
}

# --- WiX CLI ----------------------------------------------------------------
Step "Preparando WiX $WixVersion"
$wixCmd = Get-Command wix.exe -CommandType Application -ErrorAction SilentlyContinue
$wix = if ($wixCmd) { $wixCmd.Source } else { $null }
if (-not $wix) {
    $dotnetCmd = Get-Command dotnet.exe -CommandType Application -ErrorAction SilentlyContinue
    $dotnet = if ($dotnetCmd) { $dotnetCmd.Source } else { $null }
    if (-not $dotnet) { throw "No se encontró dotnet.exe (instala el .NET SDK 8+)." }
    Write-Host "   instalando wix como herramienta global"
    & $dotnet tool install --global wix --version $WixVersion
    if ($LASTEXITCODE -ne 0) {
        # Ya instalado: se reutiliza.
        & $dotnet tool update --global wix --version $WixVersion
    }
    $wix = Join-Path $env:USERPROFILE ".dotnet\tools\wix.exe"
}
if (-not (Test-Path -LiteralPath $wix)) { throw "No se encontró wix.exe tras instalarlo." }

# --- Servicio de arranque ---------------------------------------------------
# WinSW es el wrapper; el MSI lo registra como servicio y el SCM lo arranca al
# terminar la instalación. La primera vez ejecuta more-newsctl install --in-place y
# después se queda en Manual (lo hace more-newsctl).
Step "Preparando MoreNewsBootstrap"
$bootstrap = Join-Path $OutDir "bootstrap"
if (Test-Path -LiteralPath $bootstrap) { Remove-Item -LiteralPath $bootstrap -Recurse -Force }
New-Item -ItemType Directory -Force -Path $bootstrap | Out-Null
Copy-Item -LiteralPath (Join-Path $Payload "bin\winsw.exe") `
    -Destination (Join-Path $bootstrap "MoreNewsBootstrap.exe") -Force

@'
<service>
  <id>MoreNewsBootstrap</id>
  <name>More News Bootstrap</name>
  <description>Inicializa PostgreSQL y los servicios de More News la primera vez</description>
  <executable>%BASE%\..\bin\more-newsctl.exe</executable>
  <arguments>install --in-place --app-dir "%BASE%\.." --progress-json</arguments>
  <workingdirectory>%BASE%\..</workingdirectory>
  <startmode>Automatic</startmode>
  <stoptimeout>20sec</stoptimeout>
  <onfailure action="none"/>
  <logpath>%BASE%</logpath>
  <log mode="roll-by-size"><sizeThreshold>10240</sizeThreshold><keepFiles>5</keepFiles></log>
</service>
'@ | Set-Content -LiteralPath (Join-Path $bootstrap "MoreNewsBootstrap.xml") -Encoding ascii

# --- Compilar ---------------------------------------------------------------
Step "Compilando el MSI"
$out = Join-Path $OutDir ("MoreNews-{0}-{1}-x64.msi" -f $flavor, $msiVersion)
$source = Join-Path $PSScriptRoot "installer-msi.wxs"

Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
$bootstrapStart = if ($NoStart) { "none" } else { "install" }
& $wix build -arch x64 `
    -d "PayloadDir=$Payload" `
    -d "BootstrapDir=$bootstrap" `
    -d "ProductVersion=$msiVersion" `
    -d "Launcher=$launcher" `
    -d "BootstrapStart=$bootstrapStart" `
    -o $out `
    $source
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $out)) {
    throw "wix build falló."
}

$msi = Get-Item -LiteralPath $out
$sizeGb = [math]::Round($msi.Length / 1GB, 2)
Write-Host "`nMSI generado: $($msi.FullName) ($sizeGb GB)" -ForegroundColor Green
if ($msi.Length -ge 2GB) {
    Write-Warning ("El MSI supera los 2 GiB ({0} GB): GitHub Releases no acepta assets de ese tamaño; publícalo en otro host o usa la variante núcleo (sin AI)." -f $sizeGb)
}
