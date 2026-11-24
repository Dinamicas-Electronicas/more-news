# RSS2 — pruebas del XML de los servicios de Windows.
#
#   powershell -ExecutionPolicy Bypass -File windows\tests\service-xml.tests.ps1
#
# No necesita administrador ni instala nada: solo genera el XML y lo valida.
# El workflow .github/workflows/windows.yml las ejecuta antes de compilar.

$ErrorActionPreference = "Stop"
$script:failed = 0

function Assert-That([string]$Name, [bool]$Condition, [string]$Detail = "") {
    if ($Condition) {
        Write-Host ("  OK      {0}" -f $Name) -ForegroundColor Green
    } else {
        Write-Host ("  FALLO   {0} {1}" -f $Name, $Detail) -ForegroundColor Red
        $script:failed++
    }
}

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
. (Join-Path (Join-Path $root "windows") "service-xml.ps1")

$common = @{
    Exe     = 'C:\Program Files\RSS2\bin\scraper.exe'
    WorkDir = 'C:\Program Files\RSS2\bin'
    LogsDir = 'C:\ProgramData\RSS2\logs'
}

# --- 1) API: recibe los secretos y puede re-leer rss2.env -------------------
$serverEnv = [ordered]@{
    SECRET_KEY       = 'secreto'
    TTS_API_KEY      = 'clave'
    DATABASE_URL     = 'postgres://rss:x@127.0.0.1:55432/rss'
    RSS2_ENV_DIR     = 'C:\ProgramData\RSS2'
    RSS2_ENV_FILE    = 'C:\ProgramData\RSS2\rss2.env'
    RUTA_CON_ACENTOS = 'C:\ProgramData\RSS2\imágenes'
    COMODINES        = '<&>"'
}
$serverXml = New-RSS2ServiceXml @common -Id 'RSS2Server' -Description 'API & SPA <rss2>' `
    -Env $serverEnv -Account 'NT AUTHORITY\NetworkService'

try {
    $doc = [xml]$serverXml
} catch {
    Assert-That "XML del API es valido" $false $_.Exception.Message
    $doc = $null
}

Assert-That "XML del API es valido" ($null -ne $doc)
if ($doc) {
    Assert-That "id/nombre" ($doc.service.id -eq 'RSS2Server' -and $doc.service.name -eq 'RSS2Server')
    Assert-That "descripcion escapada" ($doc.service.description -eq 'API & SPA <rss2>')
    Assert-That "cuenta NetworkService" ($doc.service.serviceaccount.username -eq 'NT AUTHORITY\NetworkService')
    Assert-That "servicio depende de PostgreSQL" ($doc.service.depend -eq 'RSS2Postgres')
    $envNames = @($doc.service.env | ForEach-Object { $_.name })
    Assert-That "el API conserva SECRET_KEY" ($envNames -contains 'SECRET_KEY')
    Assert-That "el API conserva RSS2_ENV_FILE" ($envNames -contains 'RSS2_ENV_FILE')
    $accent = ($doc.service.env | Where-Object { $_.name -eq 'RUTA_CON_ACENTOS' })
    Assert-That "UTF-8 con acentos" ($accent.value -eq 'C:\ProgramData\RSS2\imágenes')
    $wild = ($doc.service.env | Where-Object { $_.name -eq 'COMODINES' })
    Assert-That "valores con caracteres especiales" ($wild.value -eq '<&>"')
}

# --- 2) Worker: sin secretos, con su puerto de salud ------------------------
$workerEnv = [ordered]@{ DB_PASS = 'x'; SECRET_KEY = 'secreto'; TTS_API_KEY = 'clave'; TZ = 'UTC' }
$filtered = Select-RSS2ServiceEnv -Map $workerEnv -EnvFile 'C:\ProgramData\RSS2\rss2.env'
Assert-That "el worker pierde SECRET_KEY" (-not $filtered.Contains('SECRET_KEY'))
Assert-That "el worker pierde TTS_API_KEY" (-not $filtered.Contains('TTS_API_KEY'))
Assert-That "el worker pierde RSS2_ENV_FILE" (-not $filtered.Contains('RSS2_ENV_FILE'))
Assert-That "el worker conserva DB_PASS" ($filtered['DB_PASS'] -eq 'x')

$workerXml = New-RSS2ServiceXml @common -Id 'RSS2Scraper' -Env $filtered `
    -Account 'NT AUTHORITY\NetworkService'
$w = [xml]$workerXml
$wNames = @($w.service.env | ForEach-Object { $_.name })
Assert-That "XML del worker sin SECRET_KEY" (-not ($wNames -contains 'SECRET_KEY'))
Assert-That "XML del worker conserva DB_PASS" ($wNames -contains 'DB_PASS')

# --- 3) Sin cuenta (LocalSystem): no debe aparecer <serviceaccount> --------
$localXml = New-RSS2ServiceXml @common -Id 'RSS2Topics' -Env $workerEnv -Account ''
$l = [xml]$localXml
Assert-That "LocalSystem no declara serviceaccount" ($null -eq $l.service.serviceaccount)
Assert-That "LocalSystem es XML valido" ($l.service.id -eq 'RSS2Topics')

Write-Host ""
if ($script:failed -eq 0) {
    Write-Host "XML de servicios: todo correcto." -ForegroundColor Green
    exit 0
}
Write-Host ("{0} comprobaciones fallidas." -f $script:failed) -ForegroundColor Red
exit 1
