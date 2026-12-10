# More News — instalacion como servicios de Windows (todo-en-uno).
#
# Lo ejecuta el instalador Inno Setup despues de copiar los ficheros. Tambien
# se puede ejecutar a mano (como administrador) para reparar una instalacion:
#
#   powershell -ExecutionPolicy Bypass -File install.ps1 -AppDir "C:\Program Files\MoreNews"
#
# Es idempotente: no borra datos y conserva la contrasena de PostgreSQL y
# SECRET_KEY ya generadas. Los procesos se registran con WinSW (no con
# New-Service sobre un .exe normal, que falla con el error 1053 porque el
# ejecutable no implementa el protocolo del SCM).

param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [switch]$SkipSeed,
    # Cuenta de los servicios de la aplicacion. NetworkService es una cuenta de
    # servicio sin privilegios de administrador; PostgreSQL ya corre asi. Con
    # "LocalSystem" se vuelve al comportamiento anterior (migracion de
    # emergencia en una VM donde la cuenta no arranque).
    [string]$ServiceAccount = "NT AUTHORITY\NetworkService",
    # El instalador lo usa para mostrar el avance (porcentaje|texto).
    [string]$ProgressFile = ""
)

$ErrorActionPreference = "Stop"

$BinDir      = Join-Path $AppDir "bin"
$PgBin       = Join-Path $AppDir "pgsql\bin"
$DataDir     = Join-Path $env:ProgramData "MoreNews"
$PgData      = Join-Path $DataDir "pgdata"
$EnvFile     = Join-Path $DataDir "more-news.env"
$LogsDir     = Join-Path $DataDir "logs"
$ServicesDir = Join-Path $DataDir "services"
$WinSW       = Join-Path $BinDir "winsw.exe"
$PgPort      = 55432
$AppPort     = 8080
$PgService   = "MoreNewsPostgres"
$AppServices = @("MoreNewsTTS", "MoreNewsTranslator", "MoreNewsEmbeddings", "MoreNewsNER", "MoreNewsLangdetect",
                 "MoreNewsEventClustering", "MoreNewsWiki", "MoreNewsTopics", "MoreNewsDiscovery", "MoreNewsScraper",
                 "MoreNewsIngestor", "MoreNewsServer")

function Write-Step([string]$msg) { Write-Host "== $msg" -ForegroundColor Cyan }
function Fail([string]$msg) { throw $msg }

# Estado para la pagina de progreso del instalador. Se escribe de forma atomica
# (temporal + Move) para que Inno nunca lea un fichero a medias.
function Report([int]$Percent, [string]$Text) {
    Write-Host ("   [{0,3}%] {1}" -f $Percent, $Text)
    if (-not $ProgressFile) { return }
    try {
        $tmp = "$ProgressFile.tmp"
        [System.IO.File]::WriteAllText($tmp, "$Percent|$Text", (New-Object System.Text.UTF8Encoding($false)))
        Move-Item -LiteralPath $tmp -Destination $ProgressFile -Force
    } catch { }
}

# La generacion del XML de WinSW vive en service-xml.ps1 para poder probarla
# sin registrar servicios (windows\tests\service-xml.tests.ps1).
. (Join-Path $PSScriptRoot "service-xml.ps1")

if (-not (Test-Path (Join-Path $PgBin "initdb.exe"))) { Fail "No existe $PgBin (paquete incompleto)" }
if (-not (Test-Path $WinSW)) { Fail "No existe $WinSW (falta el wrapper de servicios en el paquete)" }

if (Test-Path -LiteralPath (Join-Path $AppDir 'MoreNews.exe')) {
    $webViewDir = Join-Path $AppDir 'webview2'
    if (-not (Test-Path -LiteralPath (Join-Path $webViewDir 'msedgewebview2.exe'))) {
        Fail 'Falta el runtime privado de WebView2.'
    }
    & icacls.exe $webViewDir /grant '*S-1-15-2-1:(OI)(CI)(RX)' '*S-1-15-2-2:(OI)(CI)(RX)' | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail 'No se pudieron configurar los permisos de WebView2.' }
}

# Los servicios corren como NetworkService (S-1-5-20), que no pertenece al
# grupo Usuarios: sin esto no puede leer los binarios de Archivos de programa.
# Solo lectura; la escritura se concede aparte y unicamente donde hace falta.
if ($ServiceAccount -ne 'LocalSystem') {
    & icacls.exe $AppDir /grant '*S-1-5-20:(OI)(CI)(RX)' | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "No se pudo dar lectura a $ServiceAccount sobre $AppDir" }
    # Los workers de IA usan HF_HOME dentro del paquete y HuggingFace escribe
    # en el cache aunque este en modo offline. Se concede escritura solo sobre
    # ai\models (no sobre el resto de Archivos de programa).
    $hfDir = Join-Path $AppDir 'ai\models\hf'
    if (Test-Path -LiteralPath (Join-Path $AppDir 'ai\models')) {
        New-Item -ItemType Directory -Force -Path $hfDir | Out-Null
        & icacls.exe (Join-Path $AppDir 'ai\models') /grant '*S-1-5-20:(OI)(CI)(M)' | Out-Null
    }
}

New-Item -ItemType Directory -Force -Path `
    $DataDir, $LogsDir, $ServicesDir, `
    (Join-Path $DataDir "wiki_images"), (Join-Path $DataDir "tts_audio"), `
    (Join-Path $DataDir "tts_voices"), (Join-Path $DataDir "tts_tmp"), `
    (Join-Path $DataDir "models") | Out-Null

# more-news.env contiene la contrasena de PostgreSQL y SECRET_KEY: el resto de
# usuarios locales no necesita leerlos. SIDs en vez de nombres para que
# funcione en Windows en cualquier idioma.
& icacls.exe $DataDir /inheritance:r `
    /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-20:(OI)(CI)F" | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "No se pudo proteger el directorio de datos $DataDir" }

# Diagnostico en cuenta estandar (WIN-06): los logs y el marcador de
# instalacion se pueden leer sin elevar. more-news.env y pgdata siguen solo para
# SYSTEM/Administradores/NetworkService.
& icacls.exe $LogsDir /grant:r "*S-1-5-32-545:(OI)(CI)(RX)" | Out-Null
if ($LASTEXITCODE -ne 0) { Fail "No se pudieron hacer legibles los logs de $LogsDir" }

try { Start-Transcript -Path (Join-Path $LogsDir "install.log") -Append | Out-Null } catch { }

# --- utilidades -------------------------------------------------------------

function Read-EnvFile([string]$Path) {
    $map = [ordered]@{}
    if (-not (Test-Path $Path)) { return $map }
    # -Encoding UTF8: Save-EnvFile escribe UTF-8 sin BOM y PowerShell 5.1 lee
    # ANSI por defecto, lo que corrompe las rutas con acentos.
    foreach ($line in Get-Content -Path $Path -Encoding UTF8) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $parts = $line -split '=', 2
        $k = $parts[0].Trim()
        if (-not $k) { continue }
        $map[$k] = $parts[1]
    }
    return $map
}

function Save-EnvFile([string]$Path, $Map) {
    $lines = @()
    foreach ($k in $Map.Keys) { $lines += ("{0}={1}" -f $k, $Map[$k]) }
    [System.IO.File]::WriteAllLines($Path, [string[]]$lines, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-DbPassword([string]$Url) {
    $m = [regex]::Match($Url, '://[^:]+:([^@]+)@')
    if (-not $m.Success) { return "" }
    return [System.Uri]::UnescapeDataString($m.Groups[1].Value)
}

function Remove-AppServices {
    # Las versiones anteriores registraban server.exe directamente con
    # New-Service (error 1053). Se eliminan para reinstalar via WinSW.
    Get-Service -Name $AppServices -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Host "   deteniendo y eliminando servicio $($_.Name)"
        Stop-Service -Name $_.Name -ErrorAction Stop
        & sc.exe delete $_.Name | Out-Null
    }
    Start-Sleep -Seconds 1
}

function Wait-TcpPort([string]$HostName, [int]$Port, [int]$TimeoutSec) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $c.Connect($HostName, $Port)
            if ($c.Connected) { $c.Close(); return $true }
            $c.Close()
        } catch { }
        Start-Sleep -Seconds 1
    }
    return $false
}

# --- 0) parar servicios previos y comprobar el puerto -----------------------
Report 2 "Comprobando requisitos"
Write-Step "Parando servicios anteriores"
Remove-AppServices

try {
    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $AppPort)
    $probe.Start()
    $probe.Stop()
} catch {
    Fail "El puerto $AppPort esta ocupado. Cierra la aplicacion que lo usa y vuelve a ejecutar el instalador."
}

# --- 1) PostgreSQL ----------------------------------------------------------
Report 10 "Inicializando PostgreSQL"
$newCluster = $false
if (-not (Test-Path (Join-Path $PgData "PG_VERSION"))) {
    $newCluster = $true
    Write-Step "Inicializando PostgreSQL en $PgData"

    Add-Type -AssemblyName System.Web
    $pw = [System.Web.Security.Membership]::GeneratePassword(24, 6) -replace '[^A-Za-z0-9]', 'x'
    if (Test-Path -LiteralPath $PgData) { Fail "Ya existe $PgData sin PG_VERSION; se conserva para diagnóstico." }
    $programDataRoot = (Resolve-Path -LiteralPath $env:ProgramData).Path
    $staging = Join-Path $programDataRoot ('MoreNews-init-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $staging | Out-Null
    $installerSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $pwFile = Join-Path $staging 'password.txt'
    try {
        # initdb quita el SID de Administradores de su token elevado. El SID
        # del usuario sigue presente y solo necesita acceso a esta carpeta.
        & icacls.exe $staging /inheritance:r /grant:r `
            "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*${installerSid}:(OI)(CI)M" | Out-Null
        if ($LASTEXITCODE -ne 0) { Fail 'No se pudo proteger la carpeta temporal de PostgreSQL.' }
        Set-Content -LiteralPath $pwFile -Value $pw -NoNewline -Encoding ascii

        # El superusuario de PostgreSQL debe ser el mismo que usa la aplicación
        # (DATABASE_URL/DB_USER=morenews); si no, psql no puede crear la base.
        $initArgs = @('-U', 'morenews', '--auth-host=scram-sha-256', "--pwfile=$pwFile", '--encoding=UTF8', '--locale=C')
        $cluster = Join-Path $staging 'icu'
        & "$PgBin\initdb.exe" -D $cluster @initArgs --locale-provider=icu --icu-locale=es
        if ($LASTEXITCODE -ne 0) {
            Write-Warning 'initdb con ICU falló; reintentando en otra carpeta con locale C.'
            $cluster = Join-Path $staging 'locale-c'
            & "$PgBin\initdb.exe" -D $cluster @initArgs
            if ($LASTEXITCODE -ne 0) { Fail 'initdb falló' }
        }

        Add-Content -LiteralPath (Join-Path $cluster 'postgresql.conf') -Value @"

# More News
listen_addresses = '127.0.0.1'
port = $PgPort
shared_buffers = 256MB
max_connections = 100
"@
        Move-Item -LiteralPath $cluster -Destination $PgData
        & icacls.exe $PgData /reset /T | Out-Null
        if ($LASTEXITCODE -ne 0) { Fail 'No se pudieron aplicar los permisos definitivos a PostgreSQL.' }
    } finally {
        Remove-Item -LiteralPath $pwFile -Force -ErrorAction SilentlyContinue
        $resolvedStaging = Get-Item -LiteralPath $staging -ErrorAction SilentlyContinue
        if ($resolvedStaging -and (Split-Path -Parent $resolvedStaging.FullName) -eq $programDataRoot -and
            $resolvedStaging.Name -match '^MoreNews-init-[0-9a-f]{32}$' -and
            -not $resolvedStaging.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $resolvedStaging.FullName -Recurse -Force
        }
    }
} else {
    Write-Step "PostgreSQL ya inicializado; se conservan los datos"
}

if (-not (Test-Path $PgData)) { Fail "No existe $PgData" }

# initdb puede dejar el ACL limitado al usuario que lo ejecuto (el instalador
# elevado). El servicio corre como LocalSystem/NetworkService: garantizar acceso.
& icacls.exe $PgData /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-20:(OI)(CI)F" | Out-Null

# --- 2) configuracion (more-news.env) -------------------------------------------
Report 22 "Generando la configuracion"
$envMap = Read-EnvFile $EnvFile
if ($envMap.Count -eq 0) {
    if (-not $pw) {
        Fail "Falta $EnvFile y la base ya existe: no se puede recuperar la contrasena. Restaura more-news.env o empieza de cero."
    }
    $secret = -join ((1..48) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })

    $envMap = [ordered]@{
        SERVER_HOST              = "127.0.0.1"
        SERVER_PORT              = "$AppPort"
        DATABASE_URL             = "postgres://morenews:$pw@127.0.0.1:$PgPort/morenews?sslmode=disable"
        SECRET_KEY               = $secret
        REDIS_URL                = ""
        MORENEWS_DATA_DIR            = $DataDir
        PG_BIN_DIR               = $PgBin
        WIKI_IMAGES_PATH         = (Join-Path $DataDir "wiki_images")
        TTS_AUDIO_PATH           = (Join-Path $DataDir "tts_audio")
        SQL_JOBS_ENABLED         = "true"
        # 6 servicios Go x 10 conexiones + workers Python < max_connections=100
        DB_MAX_CONNS             = "10"
        RSS_POKE_INTERVAL_MIN    = "15"
        RSS_MAX_WORKERS          = "20"
        RSS_MAX_FAILURES         = "10"
        RSS_FEED_TIMEOUT         = "60"
        WIKI_SLEEP               = "5"
        WIKI_BATCH               = "40"
        TOPICS_SLEEP             = "10"
        TOPICS_BATCH             = "500"
        CLUSTERING_SLEEP         = "900"
        CLUSTERING_BATCH         = "500"
        # Workers Python (mismos nombres que usa el codigo)
        DB_HOST                  = "127.0.0.1"
        DB_PORT                  = "$PgPort"
        DB_NAME                  = "morenews"
        DB_USER                  = "morenews"
        DB_PASS                  = $pw
        TARGET_LANGS             = "es"
        LANG_DETECT_BATCH        = "1000"
        LANG_DETECT_SLEEP        = "60"
        NER_LANG                 = "es"
        NER_BATCH                = "64"
        ENTITY_CONFIG_PATH       = (Join-Path $AppDir "entity_config.json")
        EMB_MODEL                = "sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2"
        EMB_BATCH                = "128"
        EMB_DEVICE               = "cpu"
        EMB_LANGS                = "es"
        EMB_HOST                 = "127.0.0.1"
        EMB_PORT                 = "6000"
        HF_HOME                  = (Join-Path $AppDir "ai\models\hf")
        CT2_MODEL_PATH           = (Join-Path $AppDir "ai\models\nllb-ct2")
        UNIVERSAL_MODEL          = "facebook/nllb-200-distilled-600M"
        CT2_COMPUTE_TYPE         = "int8"
        MAX_SEQ_PER_CALL         = "8"
        TRANSLATOR_BATCH         = "16"
        EMBEDDINGS_URL           = "http://127.0.0.1:6000"
        TTS_URL                  = "http://127.0.0.1:7000"
        TTS_HOST                 = "127.0.0.1"
        TTS_ENGINES              = "chatterbox,melotts,openvoice"
        TTS_AUDIO_DIR            = (Join-Path $DataDir "tts_audio")
        TTS_VOICES_DIR           = (Join-Path $DataDir "tts_voices")
        TTS_TMP_DIR              = (Join-Path $DataDir "tts_tmp")
        TTS_CHATTERBOX_MODEL_DIR = (Join-Path $DataDir "models\chatterbox")
        TTS_OPENVOICE_MODEL_DIR  = (Join-Path $DataDir "models\openvoice")
    }
} else {
    Write-Step "Configuracion existente: se conserva $EnvFile"
    if ($newCluster) {
        # Se borro pgdata pero quedo more-news.env: la contrasena nueva manda.
        $envMap["DATABASE_URL"] = "postgres://morenews:$pw@127.0.0.1:$PgPort/morenews?sslmode=disable"
        $envMap["DB_PASS"] = $pw
    }
    # Claves nuevas que no existian en instalaciones anteriores.
    if (-not $envMap.Contains("SERVER_HOST"))            { $envMap["SERVER_HOST"] = "127.0.0.1" }
    if (-not $envMap.Contains("PG_BIN_DIR"))             { $envMap["PG_BIN_DIR"] = $PgBin }
    if (-not $envMap.Contains("MORENEWS_DATA_DIR"))          { $envMap["MORENEWS_DATA_DIR"] = $DataDir }
    if (-not $envMap.Contains("WIKI_IMAGES_PATH"))       { $envMap["WIKI_IMAGES_PATH"] = (Join-Path $DataDir "wiki_images") }
    if (-not $envMap.Contains("TTS_AUDIO_PATH"))         { $envMap["TTS_AUDIO_PATH"] = (Join-Path $DataDir "tts_audio") }
    if (-not $envMap.Contains("EMB_HOST"))               { $envMap["EMB_HOST"] = "127.0.0.1" }
    if (-not $envMap.Contains("TTS_HOST"))               { $envMap["TTS_HOST"] = "127.0.0.1" }
    if (-not $envMap.Contains("DB_MAX_CONNS"))           { $envMap["DB_MAX_CONNS"] = "10" }
}
if ((Test-Path -LiteralPath (Join-Path $AppDir 'ai\TTS_INSTALLED')) -and -not $envMap['TTS_API_KEY']) {
    $envMap['TTS_API_KEY'] = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
}
Save-EnvFile $EnvFile $envMap

# La ventana de escritorio (windows\desktop\main.cpp) apunta a
# http://127.0.0.1:8080 de forma fija: no puede leer more-news.env (es un secreto).
# Si alguien cambia SERVER_PORT a mano, la app abriria un puerto vacio.
if ((Test-Path -LiteralPath (Join-Path $AppDir 'MoreNews.exe')) -and
    $envMap['SERVER_PORT'] -and $envMap['SERVER_PORT'] -ne "$AppPort") {
    Fail "SERVER_PORT=$($envMap['SERVER_PORT']) en $EnvFile, pero MoreNews.exe abre el puerto $AppPort. Usa $AppPort o la variante -CoreOnly."
}

# Retirar el archivo de versiones anteriores que duplicaba credenciales.
$legacyEnv = Join-Path $BinDir "more-news-env.cmd"
if (Test-Path -LiteralPath $legacyEnv) { Remove-Item -LiteralPath $legacyEnv -Force }

$dbUrl = $envMap["DATABASE_URL"]
if (-not $dbUrl) { Fail "DATABASE_URL no esta definida en $EnvFile" }
$dbPass = Get-DbPassword $dbUrl
if (-not $dbPass) { Fail "No se pudo leer la contrasena de DATABASE_URL" }

# --- 3) servicio de PostgreSQL ---------------------------------------------
Report 32 "Registrando el servicio de PostgreSQL"
if (-not (Get-Service -Name $PgService -ErrorAction SilentlyContinue)) {
    Write-Step "Registrando servicio $PgService"
    & "$PgBin\pg_ctl.exe" register -N $PgService -D $PgData -S auto -w | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail "pg_ctl register fallo (ver Visor de eventos)" }
    if (-not (Get-Service -Name $PgService -ErrorAction SilentlyContinue)) {
        Fail "El servicio $PgService no quedo registrado"
    }
}
Start-Service $PgService -ErrorAction SilentlyContinue

Write-Step "Esperando a PostgreSQL en 127.0.0.1:$PgPort"
if (-not (Wait-TcpPort "127.0.0.1" $PgPort 90)) {
    Fail "PostgreSQL no acepta conexiones en 127.0.0.1:$PgPort"
}
Report 40 "PostgreSQL en marcha"

$env:PGPASSWORD = $dbPass
$env:PGCLIENTENCODING = "UTF8"

# --- 4) base y esquema monolítico -------------------------------------------
$exists = & "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='morenews'"
if ($LASTEXITCODE -ne 0) { Fail "No se pudo consultar la lista de bases" }
$freshDatabase = (($exists | Out-String).Trim() -ne "1")
if ($freshDatabase) {
    Write-Step "Creando base morenews"
    & "$PgBin\createdb.exe" -h 127.0.0.1 -p $PgPort -U morenews morenews
    if ($LASTEXITCODE -ne 0) { Fail "createdb fallo" }
}

$schemaFile = Join-Path $AppDir "database\schema.sql"
$seedFile   = Join-Path $AppDir "database\seed\core.sql"
if (-not (Test-Path -LiteralPath $schemaFile)) { Fail "Falta database\schema.sql en el paquete" }
if (-not (Test-Path -LiteralPath $seedFile))   { Fail "Falta database\seed\core.sql en el paquete" }

$hasSchema = (& "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -tAc "SELECT to_regclass('app.schema') IS NOT NULL" | Out-String).Trim()
if ($hasSchema -ne "t") {
    if (-not $freshDatabase) {
        Fail "La base existente no usa el esquema monolítico. Desinstala, borra C:\ProgramData\MoreNews y vuelve a instalar esta versión."
    }
    Write-Step "Aplicando el esquema monolítico"
    Report 45 "Aplicando el esquema de la base"
    & "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -v ON_ERROR_STOP=1 -q -f $schemaFile
    if ($LASTEXITCODE -ne 0) { Fail "database\schema.sql falló (ver $LogsDir\install.log)" }
    & "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -v ON_ERROR_STOP=1 -q -f $seedFile
    if ($LASTEXITCODE -ne 0) { Fail "database\seed\core.sql falló (ver $LogsDir\install.log)" }
    $schemaHash = (Get-FileHash -LiteralPath $schemaFile -Algorithm SHA256).Hash.ToLowerInvariant()
    & "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -q -c "UPDATE app.schema SET sha256='$schemaHash', applied_at=now() WHERE id" | Out-Null
    Report 60 "Esquema aplicado"
} else {
    Write-Step "Esquema monolítico existente; se conserva"
    Report 60 "Esquema existente"
}

$seedMarker = Join-Path $DataDir "feeds-initialized"
if (-not $SkipSeed -and -not (Test-Path -LiteralPath $seedMarker)) {
    $feedCount = (& "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -tAc "SELECT count(*) FROM feeds;" | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { Fail "No se pudo comprobar la tabla de feeds" }
    if ($feedCount -eq "0" -and -not (Test-Path (Join-Path $DataDir "install-ok.txt"))) {
        Write-Step "Sembrando feeds"
        & (Join-Path $AppDir "seed-feeds.ps1") -AppDir $AppDir -PgBin $PgBin -DbPort $PgPort -DbPass $dbPass
        if ($LASTEXITCODE -ne 0) { Fail "La siembra de feeds fallo" }
    } else {
        Write-Step "Se conserva la seleccion de feeds existente ($feedCount)"
    }
    Set-Content -LiteralPath $seedMarker -Value "1" -Encoding ascii
}
Report 65 "Feeds preparados"

# El scheduler SQL solo tiene sentido si el traductor esta instalado; related y
# coocurrencias son SQL puro y siempre se pueden activar.
$flagKeys = "'sql_related', 'sql_cooccurrences'"
if (Test-Path (Join-Path $AppDir "ai\models\nllb-ct2\model.bin")) {
    $flagKeys = "'sql_translation_scheduler', 'sql_related', 'sql_cooccurrences'"
}
Write-Step "Activando trabajos SQL"
& "$PgBin\psql.exe" -h 127.0.0.1 -p $PgPort -U morenews -d morenews -v ON_ERROR_STOP=1 -q -c @"
UPDATE app.feature_flags SET enabled = true WHERE key IN ($flagKeys);
"@
if ($LASTEXITCODE -ne 0) {
    Write-Warning "No se pudieron activar las feature flags (base sin migrar?)"
}

# --- 5) servicios con WinSW -------------------------------------------------
function Install-WinSWService {
    param(
        [string]$Id,
        [string]$Exe,
        [string]$Arguments,
        [string]$WorkDir,
        [string]$Description,
        [hashtable]$ExtraEnv = @{},
        [int]$HealthPort = 0,
        # Solo el API y el servicio de voz necesitan SECRET_KEY (firma de los
        # JWT) y TTS_API_KEY. Pasarselos a todos ampliaba el alcance de
        # cualquier fallo en un worker.
        [switch]$AllowSecrets
    )

    if (-not (Test-Path $Exe)) {
        Fail "Falta el ejecutable del servicio ${Id}: $Exe"
    }
    if (-not (Test-Path $WorkDir)) { $WorkDir = Split-Path $Exe -Parent }

    $svcExe  = Join-Path $ServicesDir "$Id.exe"
    $svcXml  = Join-Path $ServicesDir "$Id.xml"
    Remove-Item $svcExe -Force -ErrorAction SilentlyContinue
    Copy-Item $WinSW $svcExe -Force

    $pairs = Select-MoreNewsServiceEnv -Map $envMap -AllowSecrets:$AllowSecrets -EnvFile $EnvFile
    foreach ($k in $ExtraEnv.Keys) { $pairs[$k] = [string]$ExtraEnv[$k] }
    if ($HealthPort -gt 0) { $pairs["WORKER_HEALTH_PORT"] = "$HealthPort" }

    $serviceXmlArgs = @{
        Id          = $Id
        Description = $Description
        Exe         = $Exe
        Arguments   = $Arguments
        WorkDir     = $WorkDir
        LogsDir     = $LogsDir
        Env         = $pairs
    }

    $xml = New-MoreNewsServiceXml @serviceXmlArgs -Account $ServiceAccount
    [System.IO.File]::WriteAllText($svcXml, $xml, (New-Object System.Text.UTF8Encoding($false)))

    Write-Host "   registrando $Id"
    & $svcExe install | Out-Null
    if ($LASTEXITCODE -ne 0) {
        # Un servicio borrado hace un instante puede seguir "marked for deletion".
        & sc.exe delete $Id | Out-Null
        Start-Sleep -Seconds 2
        & $svcExe install | Out-Null
    }
    if ($LASTEXITCODE -ne 0 -and $ServiceAccount -and $ServiceAccount -ne 'LocalSystem') {
        # La cuenta configurada no se pudo aplicar en este equipo: se degrada a
        # LocalSystem para no dejar la instalacion a medias, y se registra.
        Write-Warning "No se pudo registrar $Id con la cuenta $ServiceAccount; se usa LocalSystem."
        [System.IO.File]::WriteAllText($svcXml, (New-MoreNewsServiceXml @serviceXmlArgs -Account ""), (New-Object System.Text.UTF8Encoding($false)))
        Add-Content -LiteralPath (Join-Path $LogsDir "install.log") `
            -Value "AVISO: $Id corre como LocalSystem (no se pudo aplicar $ServiceAccount)."
        & $svcExe install | Out-Null
    }
    if ($LASTEXITCODE -ne 0) { Fail "WinSW no pudo instalar el servicio $Id" }

    # WinSW puede ignorar <serviceaccount> (sobre todo si no hay contrasena) y
    # dejar el servicio como LocalSystem sin devolver error. El SCM es la
    # fuente de verdad: se comprueba y, si hace falta, se aplica con sc.exe.
    if ($ServiceAccount -and $ServiceAccount -ne 'LocalSystem') {
        $actual = (Get-CimInstance Win32_Service -Filter "Name='$Id'" -ErrorAction SilentlyContinue).StartName
        if ($actual -and $actual -ne $ServiceAccount) {
            & sc.exe config $Id obj= "$ServiceAccount" | Out-Null
            $actual = (Get-CimInstance Win32_Service -Filter "Name='$Id'" -ErrorAction SilentlyContinue).StartName
            Write-Warning "Cuenta de ${Id}: solicitada=$ServiceAccount efectiva=$actual"
        }
    }

    try { Start-Service -Name $Id -ErrorAction Stop } catch {
        Start-Sleep -Seconds 2
        Start-Service -Name $Id -ErrorAction SilentlyContinue
    }
    for ($i = 0; $i -lt 20; $i++) {
        $s = Get-Service -Name $Id -ErrorAction SilentlyContinue
        if ($s -and $s.Status -eq "Running") { break }
        Start-Sleep -Seconds 1
    }
    $s = Get-Service -Name $Id -ErrorAction SilentlyContinue
    if ((-not $s -or $s.Status -ne "Running") -and $ServiceAccount -and $ServiceAccount -ne 'LocalSystem') {
        # Ultimo recurso documentado: la cuenta no arranca en este equipo.
        & sc.exe config $Id obj= "LocalSystem" | Out-Null
        Write-Warning "AVISO: $Id no arranco con $ServiceAccount; se degrada a LocalSystem."
        Start-Service -Name $Id -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 20; $i++) {
            $s = Get-Service -Name $Id -ErrorAction SilentlyContinue
            if ($s -and $s.Status -eq "Running") { break }
            Start-Sleep -Seconds 1
        }
        $s = Get-Service -Name $Id -ErrorAction SilentlyContinue
    }
    if (-not $s -or $s.Status -ne "Running") {
        Fail "El servicio $Id no arranco. Revisa $LogsDir\$Id.err.log"
    }
}

Write-Step "Registrando servicios de la aplicacion"
Report 70 "Registrando los 12 servicios"

Install-WinSWService -Id "MoreNewsServer" -Exe (Join-Path $BinDir "server.exe") -Arguments "" `
    -WorkDir $BinDir -Description "More News API + SPA + scheduler SQL" -AllowSecrets

Install-WinSWService -Id "MoreNewsIngestor" -Exe (Join-Path $BinDir "rss-ingestor.exe") -Arguments "" `
    -WorkDir $BinDir -Description "More News ingestor RSS"

$goWorkers = @(
    @("MoreNewsScraper",         "scraper.exe",          "More News scraper (contenido de noticias)", 18081),
    @("MoreNewsDiscovery",       "discovery.exe",        "More News descubrimiento de feeds",         18082),
    @("MoreNewsTopics",          "topics.exe",           "More News clasificacion por topics",        18083),
    @("MoreNewsWiki",            "wiki_worker.exe",      "More News resumenes de Wikipedia",          18084),
    @("MoreNewsEventClustering", "event_clustering.exe", "More News agrupacion de eventos",           18085)
)
foreach ($w in $goWorkers) {
    Install-WinSWService -Id $w[0] -Exe (Join-Path $BinDir $w[1]) -Arguments "" `
        -WorkDir $BinDir -Description $w[2] -HealthPort $w[3]
}

# Workers de IA (si el AI pack esta en el payload)
$AiPython = Join-Path $AppDir "ai\python.exe"
if (Test-Path $AiPython) {
    Write-Step "Configurando workers de IA"
    $AiApp = Join-Path $AppDir "ai\app"
    $AiTr  = Join-Path $AppDir "ai\translator"
    $AiRunner = Join-Path $AppDir 'ai\run-worker.py'
    $AiModels = Join-Path $AppDir 'ai\models'
    $translationOnly = Test-Path -LiteralPath (Join-Path $AppDir 'ai\TRANSLATION_ONLY')
    if (-not (Test-Path -LiteralPath $AiRunner)) { Fail 'Falta el lanzador de workers Python de More News' }
    $requiredModels = @('nllb-ct2\model.bin', 'nllb-tokenizer\tokenizer_config.json')
    if (-not $translationOnly) { $requiredModels += 'embeddings\modules.json' }
    foreach ($file in $requiredModels) {
        if (-not (Test-Path -LiteralPath (Join-Path $AiModels $file))) {
            Fail "El paquete de IA no incluye $file"
        }
    }

    $aiWorkers = @()
    $aiWorkers += ,@('MoreNewsLangdetect', 'langdetect_worker', 'More News deteccion de idioma')
    if (-not $translationOnly) {
        $aiWorkers += ,@('MoreNewsNER', 'ner_worker', 'More News NER (entidades)')
        $aiWorkers += ,@('MoreNewsEmbeddings', 'embeddings_worker', 'More News embeddings')
    }
    foreach ($w in $aiWorkers) {
        $entry = Join-Path $AiApp ('workers\{0}.py' -f $w[1])
        if (-not (Test-Path -LiteralPath $entry)) { Fail "Falta $entry" }
        Install-WinSWService -Id $w[0] -Exe $AiPython -Arguments ('"{0}" app workers.{1}' -f $AiRunner, $w[1]) `
            -WorkDir $AiApp -Description $w[2] -ExtraEnv @{
                HF_HUB_OFFLINE = '1'
                EMB_MODEL_PATH = (Join-Path $AiModels 'embeddings')
            }
    }

    Install-WinSWService -Id 'MoreNewsTranslator' -Exe $AiPython `
        -Arguments ('"{0}" translator workers.ctranslator_worker' -f $AiRunner) -WorkDir $AiTr `
        -Description 'More News traductor NLLB' -ExtraEnv @{
            HF_HUB_OFFLINE = '1'
            CT2_TOKENIZER_PATH = (Join-Path $AiModels 'nllb-tokenizer')
            CT2_DEVICE = 'cpu'
            CT2_COMPUTE_TYPE = 'int8'
            CT2_INTER_THREADS = '2'
            REDIS_URL = ' '
        }

    if (Test-Path (Join-Path $AppDir "ai\TTS_INSTALLED")) {
        Install-WinSWService -Id "MoreNewsTTS" -Exe $AiPython -Arguments ('"{0}" app workers.tts_worker' -f $AiRunner) `
            -WorkDir $AiApp -Description "More News sintesis de voz" -AllowSecrets -ExtraEnv @{
                HF_HUB_OFFLINE = '1'
                HF_HOME = (Join-Path $AiModels 'hf')
                NLTK_DATA = (Join-Path $AiModels 'nltk')
                TTS_CHATTERBOX_MODEL_DIR = (Join-Path $AiModels 'chatterbox')
                TTS_OPENVOICE_MODEL_DIR = (Join-Path $AiModels 'openvoice')
                TTS_OPENVOICE_BASE_SPEAKERS = (Join-Path $AiModels 'openvoice\base_speakers\manifest.json')
                TTS_BUILTIN_VOICES_MANIFEST = (Join-Path $AiModels 'openvoice\voices\manifest.json')
            }
    }
}

# --- 6) comprobacion --------------------------------------------------------
# El API corre como NetworkService y necesita arrancar/parar los servicios
# desde el panel de Sistema. Se concede solo START/STOP (RP/WP).
function Grant-MoreNewsServiceControl {
    param([string]$Name)
    if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) { return }
    $sd = (& sc.exe sdshow $Name) -join ''
    if (-not $sd) { return }
    if ($sd -match 'RPWP;;;S-1-5-20') { return }
    $new = $sd -replace '^D:', 'D:(A;;RPWP;;;S-1-5-20)'
    & sc.exe sdset $Name $new | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "No se pudieron conceder permisos de control sobre $Name"
    }
}
Report 82 "Concediendo control de servicios al panel"
foreach ($svcName in @($PgService) + $AppServices) { Grant-MoreNewsServiceControl $svcName }

Report 85 "Servicios registrados; comprobando el API"
Write-Step "Comprobando la API en http://127.0.0.1:$AppPort/health"
$ok = $false
for ($i = 0; $i -lt 120; $i++) {
    try {
        $r = Invoke-WebRequest -UseBasicParsing -Uri "http://127.0.0.1:$AppPort/health" -TimeoutSec 3
        if ($r.StatusCode -eq 200) { $ok = $true; break }
    } catch { }
    Start-Sleep -Seconds 1
}

if (-not $ok) {
    Write-Host ""
    Write-Host "== Ultimas lineas de $LogsDir\MoreNewsServer.err.log" -ForegroundColor Yellow
    $errLog = Join-Path $LogsDir "MoreNewsServer.err.log"
    if (Test-Path $errLog) { Get-Content $errLog -Tail 40 | Write-Host }
    Fail "La API no respondio en 120 s. Revisa $LogsDir"
}

Set-Content -Path (Join-Path $DataDir "install-ok.txt") -Encoding ascii `
    -Value ("installed_at=" + (Get-Date).ToString("s") + "`napp_dir=$AppDir`nport=$AppPort`nservice_account=$ServiceAccount`nservice_account_effective=" + ((Get-CimInstance Win32_Service -Filter "Name='MoreNewsServer'" -ErrorAction SilentlyContinue).StartName))
# El marcador lo lee verify.ps1 desde una cuenta estandar.
& icacls.exe (Join-Path $DataDir "install-ok.txt") /grant "*S-1-5-32-545:(R)" | Out-Null

Write-Host ""
Write-Host "More News listo: http://127.0.0.1:$AppPort" -ForegroundColor Green
Report 100 "Instalacion completada"
try { Stop-Transcript | Out-Null } catch { }
