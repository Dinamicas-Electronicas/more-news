# More News — siembra de feeds para la instalacion Windows.
#
# Equivalente a scripts/seed-feeds.sh: usa el psql.exe
# empaquetado y el feeds.csv del repositorio. Es idempotente
# (ON CONFLICT (url) DO NOTHING), asi que se puede ejecutar en cada upgrade.
#
# Uso:
#   seed-feeds.ps1 -AppDir "C:\Program Files\MoreNews"
#   seed-feeds.ps1 -AppDir "..." -Csv "C:\ruta\feeds.csv"

param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [string]$PgBin = "",
    [string]$DbHost = "127.0.0.1",
    [int]$DbPort = 55432,
    [string]$DbUser = "morenews",
    [string]$DbName = "morenews",
    [string]$DbPass = "",
    [string]$Csv = ""
)

$ErrorActionPreference = "Stop"

if (-not $PgBin) { $PgBin = Join-Path $AppDir "pgsql\bin" }
if (-not $Csv)   { $Csv = Join-Path $AppDir "feeds.csv" }
$Psql = Join-Path $PgBin "psql.exe"
if (-not (Test-Path $Psql)) { throw "No existe $Psql" }
if (-not (Test-Path $Csv))  { throw "No existe el CSV de feeds: $Csv" }

$env:PGPASSWORD = $DbPass
$env:PGCLIENTENCODING = "UTF8"
$env:PGCONNECT_TIMEOUT = "10"

$PsqlBase = @("-h", $DbHost, "-p", "$DbPort", "-U", $DbUser, "-d", $DbName, "-v", "ON_ERROR_STOP=1", "-q")

function Invoke-Sql([string]$Sql) {
    & $Psql @PsqlBase -c $Sql
    if ($LASTEXITCODE -ne 0) { throw "psql fallo: $Sql" }
}

Write-Host "==> Sembrando feeds desde $Csv"

Invoke-Sql @"
CREATE UNLOGGED TABLE IF NOT EXISTS _seed_feeds (
    id            INTEGER,
    nombre        TEXT,
    descripcion   TEXT,
    url           TEXT,
    categoria_id  INTEGER,
    categoria     TEXT,
    pais_id       INTEGER,
    pais          TEXT,
    idioma        TEXT,
    activo        TEXT,
    fallos        TEXT
);
"@
Invoke-Sql "TRUNCATE _seed_feeds;"

# \copy es una meta-orden de psql: lee el CSV con el cliente, no con el
# servidor. Asi no hace falta que el servicio de Postgres tenga permiso sobre
# la ruta, y se evita el problema de codificacion de la tuberia en PS 5.1.
# Las barras se pasan en positivo: psql interpreta las secuencias de escape
# dentro de las comillas de sus meta-ordenes y "C:\Users\..." se corrompe.
$csvPath = ($Csv -replace '\\', '/').Replace("'", "''")
Invoke-Sql "\copy _seed_feeds FROM '$csvPath' WITH (FORMAT csv, HEADER true)"

$before = [int](& $Psql @PsqlBase -tA -c "SELECT count(*) FROM feeds;")
if ($LASTEXITCODE -ne 0) { throw "No se pudo contar feeds" }

Invoke-Sql @"
INSERT INTO feeds (nombre, descripcion, url, categoria_id, pais_id, idioma, activo, fallos)
SELECT
    NULLIF(btrim(s.nombre), ''),
    NULLIF(btrim(s.descripcion), ''),
    btrim(s.url),
    c.id,
    p.id,
    NULLIF(left(lower(btrim(coalesce(s.idioma, ''))), 2), ''),
    CASE
        WHEN lower(btrim(coalesce(s.activo, 'true'))) IN ('true', 't', '1', 'yes', 'si') THEN TRUE
        ELSE FALSE
    END,
    CASE
        WHEN btrim(coalesce(s.fallos, '')) ~ '^[0-9]+$' THEN btrim(s.fallos)::integer
        ELSE 0
    END
FROM _seed_feeds s
LEFT JOIN categorias c ON c.nombre = btrim(s.categoria)
LEFT JOIN paises p     ON p.nombre = btrim(s.pais)
WHERE coalesce(btrim(s.url), '') <> ''
ON CONFLICT (url) DO NOTHING;
"@

Invoke-Sql "DROP TABLE IF EXISTS _seed_feeds;"

$after = [int](& $Psql @PsqlBase -tA -c "SELECT count(*) FROM feeds;")
if ($LASTEXITCODE -ne 0) { throw "No se pudo contar feeds" }

Write-Host ("==> Feeds en la base de datos: {0} (nuevos: {1})" -f $after, ($after - $before))
