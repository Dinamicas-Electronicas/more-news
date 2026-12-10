# More News — runner de migraciones para la instalacion Windows (SDD 12).
#
# Equivalente a scripts/migrations.sh, pero usando el psql.exe empaquetado en
# <app>\pgsql\bin. init-db/ solo se aplica entero en una base nueva; en una base
# existente este script aplica SOLO lo pendiente y rechaza migraciones ya
# aplicadas cuyo checksum haya cambiado.
#
# Uso:
#   migrate.ps1 -AppDir "C:\Program Files\MoreNews" -Mode status
#   migrate.ps1 -AppDir "C:\Program Files\MoreNews"              # aplicar pendientes
#   migrate.ps1 -AppDir "C:\Program Files\MoreNews" -Mode baseline
#
# Lo llama install.ps1; tambien se puede ejecutar a mano tras una actualizacion.

param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [string]$PgBin = "",
    [string]$DbHost = "127.0.0.1",
    [int]$DbPort = 55432,
    [string]$DbUser = "morenews",
    [string]$DbName = "morenews",
    [string]$DbPass = "",
    [ValidateSet("apply", "status", "baseline")][string]$Mode = "apply",
    [string]$InitDir = ""
)

$ErrorActionPreference = "Stop"

if (-not $PgBin)     { $PgBin = Join-Path $AppDir "pgsql\bin" }
if (-not $InitDir)   { $InitDir = Join-Path $AppDir "init-db" }
$Psql = Join-Path $PgBin "psql.exe"
if (-not (Test-Path $Psql)) { throw "No existe $Psql (paquete incompleto)" }
if (-not (Test-Path $InitDir)) { throw "No existe $InitDir" }

$env:PGPASSWORD = $DbPass
$env:PGCLIENTENCODING = "UTF8"
$env:PGCONNECT_TIMEOUT = "10"

$PsqlBase = @("-h", $DbHost, "-p", "$DbPort", "-U", $DbUser, "-d", $DbName, "-v", "ON_ERROR_STOP=1")

function Invoke-PsqlQuery([string]$Sql) {
    # Windows PowerShell wraps redirected native stderr in ErrorRecord, even
    # for PostgreSQL notices. psql reports real failures via its exit code.
    $ErrorActionPreference = 'Continue'
    $out = & $Psql @PsqlBase -tA -c $Sql 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "psql fallo: $Sql`n$($out -join "`n")"
    }
    return (($out | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | Out-String).Trim())
}

function Invoke-PsqlFile([string]$File) {
    $ErrorActionPreference = 'Continue'
    & $Psql @PsqlBase -q -c 'SET client_min_messages TO warning' -f $File
    if ($LASTEXITCODE -ne 0) {
        throw "Fallo aplicando $([IO.Path]::GetFileName($File))"
    }
}

function Get-Checksum([string]$File) {
    return (Get-FileHash -Algorithm SHA256 -Path $File).Hash.ToLowerInvariant()
}

function Get-Version([string]$File) {
    return [IO.Path]::GetFileNameWithoutExtension($File)
}

function Get-AppliedChecksum([string]$Version) {
    $v = $Version.Replace("'", "''")
    return (Invoke-PsqlQuery "SELECT checksum FROM app.schema_migrations WHERE version = '$v'")
}

$Files = @(Get-ChildItem -Path (Join-Path $InitDir "*.sql"))

# Orden ordinal (como `sort` en C), no el de la cultura de Windows: las dos
# migraciones 99-* deben aplicarse en el mismo orden que en Linux.
try {
    $selector = [Func[System.IO.FileInfo, string]] { param($f) $f.Name }
    $Files = @([System.Linq.Enumerable]::OrderBy([System.IO.FileInfo[]]$Files, $selector, [System.StringComparer]::Ordinal))
} catch {
    $Files = @($Files | Sort-Object Name)
}

function Ensure-Ledger {
    if ((Invoke-PsqlQuery "SELECT to_regclass('app.schema_migrations') IS NOT NULL") -ne "t") {
        $ledger = Join-Path $InitDir "73-schema-migrations.sql"
        if (-not (Test-Path $ledger)) { throw "Falta $ledger" }
        Write-Host "== Creando app.schema_migrations"
        Invoke-PsqlFile $ledger
    }
}

function Get-LedgerCount {
    return [int](Invoke-PsqlQuery "SELECT count(*) FROM app.schema_migrations")
}

function Test-SchemaExists {
    return ((Invoke-PsqlQuery "SELECT to_regclass('public.noticias') IS NOT NULL") -eq "t")
}

# --- --status ---------------------------------------------------------------
if ($Mode -eq "status") {
    if ((Invoke-PsqlQuery "SELECT to_regclass('app.schema_migrations') IS NOT NULL") -ne "t") {
        Write-Host "app.schema_migrations no existe: la base es anterior a esta migracion."
        Write-Host "Ejecuta: migrate.ps1 -Mode baseline"
        return
    }
    $applied = 0; $pending = 0; $mismatch = 0
    foreach ($f in $Files) {
        $v = Get-Version $f
        $c = Get-Checksum $f
        $dbC = Get-AppliedChecksum $v
        if (-not $dbC) {
            Write-Host ("  PENDIENTE  {0}" -f $v); $pending++
        } elseif ($dbC -ne $c) {
            Write-Host ("  MODIFICADA {0}" -f $v); $mismatch++
        } else {
            $applied++
        }
    }
    Write-Host ""
    Write-Host ("Aplicadas: {0} ; Pendientes: {1} ; Modificadas: {2}" -f $applied, $pending, $mismatch)
    if ($mismatch -ne 0) { throw "Hay $mismatch migraciones modificadas despues de aplicarse." }
    return
}

# --- --baseline -------------------------------------------------------------
if ($Mode -eq "baseline") {
    Ensure-Ledger
    if ((Get-LedgerCount) -ne 0) {
        throw "El registro ya tiene filas; -Mode baseline solo se usa una vez."
    }
    Write-Host ("== Registrando {0} migraciones ya presentes (sin aplicarlas)" -f $Files.Count)
    foreach ($f in $Files) {
        $v = Get-Version $f
        $c = Get-Checksum $f
        Invoke-PsqlQuery "SELECT app.record_migration('$v', '$c')" | Out-Null
    }
    Write-Host "== Baseline registrado."
    return
}

# --- aplicar ----------------------------------------------------------------
Ensure-Ledger

if ((Get-LedgerCount) -eq 0 -and (Test-SchemaExists)) {
    Write-Host "La base YA tiene esquema pero app.schema_migrations esta vacia." -ForegroundColor Yellow
    Write-Host "Si se creo antes de la migracion 73:"
    Write-Host "    migrate.ps1 -Mode baseline"
    Write-Host "    migrate.ps1"
    throw "La base tiene esquema pero no tiene registro de migraciones."
}

$appliedNow = 0; $skipped = 0
foreach ($f in $Files) {
    $v = Get-Version $f
    $c = Get-Checksum $f
    $dbC = Get-AppliedChecksum $v

    if ($dbC -and $dbC -ne $c) {
        throw "$v ya aplicada con otro checksum. No edites migraciones aplicadas: crea la siguiente."
    }
    if ($dbC) {
        $skipped++
        continue
    }

    Write-Host "== Aplicando $v"
    Invoke-PsqlFile $f
    Invoke-PsqlQuery "SELECT app.record_migration('$v', '$c')" | Out-Null
    $appliedNow++
}

Write-Host ""
Write-Host ("Aplicadas ahora: {0} ; Ya estaban: {1}" -f $appliedNow, $skipped)
