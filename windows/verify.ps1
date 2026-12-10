# More News — comprobacion rapida de una instalacion Windows.
#
# Pensado para la VM de pruebas y para soporte:
#   powershell -ExecutionPolicy Bypass -File verify.ps1 -AppDir "C:\Program Files\MoreNews"
#
# Comprueba: servicios, API, PostgreSQL, version de pg_dump y volumen de datos.

param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [int]$Port = 8080,
    [int]$PgPort = 55432,
    [string]$DbUser = "morenews",
    [string]$DbName = "morenews",
    [switch]$RequireDesktop,
    # Para diagnosticar una copia o un sandbox sin tocar la instalacion real.
    # Por defecto: %ProgramData%\MoreNews y su more-news.env.
    [string]$DataDir = "",
    [string]$EnvFile = "",
    [switch]$SkipServices
)

$ErrorActionPreference = "Continue"

if (-not $DataDir) { $DataDir = Join-Path $env:ProgramData "MoreNews" }
if (-not $EnvFile) { $EnvFile = Join-Path $DataDir "more-news.env" }
$PgBin   = Join-Path $AppDir "pgsql\bin"
$fails   = 0

function Check([string]$Name, [bool]$Ok, [string]$Detail = "") {
    if ($Ok) {
        Write-Host ("  OK      {0} {1}" -f $Name, $Detail) -ForegroundColor Green
    } else {
        Write-Host ("  FALLO   {0} {1}" -f $Name, $Detail) -ForegroundColor Red
        $script:fails++
    }
}

Write-Host "== Servicios"
$requiredServices = @()
if (-not $SkipServices) {
    $requiredServices = @("MoreNewsPostgres", "MoreNewsServer", "MoreNewsIngestor", "MoreNewsScraper", "MoreNewsDiscovery",
                          "MoreNewsTopics", "MoreNewsWiki", "MoreNewsEventClustering")
    if (Test-Path (Join-Path $AppDir "ai\python.exe")) {
        $requiredServices += @('MoreNewsLangdetect', 'MoreNewsTranslator')
        if (-not (Test-Path -LiteralPath (Join-Path $AppDir 'ai\TRANSLATION_ONLY'))) {
            $requiredServices += @('MoreNewsNER', 'MoreNewsEmbeddings')
        }
    }
    if (Test-Path (Join-Path $AppDir "ai\TTS_INSTALLED")) { $requiredServices += "MoreNewsTTS" }
} else {
    Write-Host "  INFO    comprobacion de servicios omitida (-SkipServices)" -ForegroundColor DarkGray
}
foreach ($name in $requiredServices) {
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($svc) {
        Check $name ($svc.Status -eq "Running") "[$($svc.Status)]"
    } else {
        Check $name $false "[no instalado]"
    }
}

# Cuenta efectiva (WIN-02/WIN-04). Si aparece LocalSystem es la degradacion que
# install.ps1 registra en install.log cuando no pudo aplicar la cuenta.
foreach ($name in $requiredServices) {
    $svc = Get-CimInstance -ClassName Win32_Service -Filter "Name='$name'" -ErrorAction SilentlyContinue
    if ($svc) {
        $note = if ($svc.StartName -match 'LocalSystem') { ' (privilegios completos)' } else { '' }
        Write-Host ("  INFO    {0}: {1}{2}" -f $name, $svc.StartName, $note) -ForegroundColor DarkGray
    }
}

Write-Host "== API"
if ($RequireDesktop) {
    Check "MoreNews.exe" (Test-Path -LiteralPath (Join-Path $AppDir 'MoreNews.exe'))
    Check "WebView2 privado" (Test-Path -LiteralPath (Join-Path $AppDir 'webview2\msedgewebview2.exe'))
}
try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 5
    Check "GET /health" ($r.StatusCode -eq 200) "[$($r.StatusCode)]"
    if ($RequireDesktop) { Check "Identificador de More News Desktop" ($r.Headers['X-MoreNews-Desktop'] -eq '1') }
} catch {
    Check "GET /health" $false $_.Exception.Message
}
try {
    $r = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$Port/" -TimeoutSec 5
    Check "GET /" ($r.StatusCode -eq 200 -and $r.Content -match '<html\b')
} catch {
    Check "GET /" $false $_.Exception.Message
}

Write-Host "== PostgreSQL"
Check "pg_dump" (Test-Path (Join-Path $PgBin "pg_dump.exe"))
$pgIsReady = Join-Path $PgBin "pg_isready.exe"
if (Test-Path $pgIsReady) {
    & $pgIsReady -h 127.0.0.1 -p $PgPort -q
    Check "pg_isready" ($LASTEXITCODE -eq 0)
}

# more-news.env solo lo pueden leer SYSTEM/Administradores/NetworkService. Desde una
# cuenta estandar las comprobaciones de base de datos no son posibles: se
# avisan y se sigue, en vez de dar la instalacion por rota.
$envBody = $null
$envState = 'unreadable'
try {
    if (Test-Path -LiteralPath $EnvFile -ErrorAction Stop) {
        $envState = 'readable'
        $envBody = Get-Content -LiteralPath $EnvFile -Encoding UTF8 -ErrorAction Stop
    } else {
        $envState = 'missing'
    }
} catch { $envBody = $null }
if (-not $envBody) {
    if ($envState -eq 'missing') {
        Check "$EnvFile" $false
    } else {
        Write-Host ("  INFO    no se puede leer {0} sin elevacion: se omiten las comprobaciones de base de datos" -f $EnvFile) -ForegroundColor DarkGray
        Write-Host "  INFO    ejecuta de nuevo como administrador para verificar pgvector, feeds y migraciones" -ForegroundColor DarkGray
    }
} else {
    $url = ($envBody | Where-Object { $_ -like "DATABASE_URL=*" } | Select-Object -First 1)
    if ($url) {
        $pw = [regex]::Match($url, '://[^:]+:([^@]+)@').Groups[1].Value
        $env:PGPASSWORD = $pw
        $psql = Join-Path $PgBin "psql.exe"
        if (Test-Path $psql) {
            $vector = (& $psql -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName -tAc "SELECT '[1,2]'::vector <-> '[1,2]'::vector;" | Out-String).Trim()
            Check "consulta pgvector" ($LASTEXITCODE -eq 0 -and $vector -eq "0")
            $feeds = (& $psql -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName -tAc "SELECT count(*) FROM feeds;" | Out-String).Trim()
            $news  = (& $psql -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName -tAc "SELECT count(*) FROM noticias;" | Out-String).Trim()
            $schema = (& $psql -h 127.0.0.1 -p $PgPort -U $DbUser -d $DbName -tAc "SELECT version FROM app.schema WHERE id;" | Out-String).Trim()
            Check "feeds"    ([int]$feeds -gt 0) "=$feeds"
            Check "esquema"  ($schema -ne "") "=$schema"
            Write-Host ("  INFO    noticias = {0}" -f $news) -ForegroundColor DarkGray
        }
    }
}

Write-Host ""
if ($fails -eq 0) {
    Write-Host "Todo correcto." -ForegroundColor Green
    exit 0
}
Write-Host ("{0} comprobaciones fallidas. Logs: {1}" -f $fails, (Join-Path $DataDir "logs")) -ForegroundColor Red
exit 1
