# More News - comprobaciones del instalador de Windows.
#
#   powershell -ExecutionPolicy Bypass -File windows\tests\install-script.tests.ps1
#
# No instala nada: valida que el script y los dumps SQL sean compatibles con el
# PostgreSQL 16.6 que empaqueta el instalador.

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
$installScript = Get-Content (Join-Path $root "windows\install.ps1") -Raw

# --- 1) PostgreSQL: initdb debe crear el mismo usuario que usa la app -------
# Si initdb crea "rss" pero DATABASE_URL usa "morenews", la instalación falla
# al consultar la lista de bases (rol inexistente).
$initdbArgs = [regex]::Match($installScript, "initArgs\s*=\s*@\([^\r\n]*")
Assert-That "install.ps1 crea el superusuario morenews" `
    ($initdbArgs.Success -and $initdbArgs.Value -match "'-U',\s*'morenews'") `
    $initdbArgs.Value
Assert-That "install.ps1 no crea el superusuario rss" (-not ($initdbArgs.Value -match "'rss'"))

$dbUrl = [regex]::Match($installScript, 'DATABASE_URL\s*=\s*"([^"]+)"')
Assert-That "DATABASE_URL usa el usuario morenews" `
    ($dbUrl.Success -and $dbUrl.Groups[1].Value -match '^postgres://morenews:') `
    $dbUrl.Groups[1].Value

# --- 2) Los dumps no deben usar \restrict ni \unrestrict --------------------
# pg_dump 16.16 los añade, pero psql 16.6 (el del paquete de Windows) no los
# reconoce y aborta la instalación con "orden \restrict no válida".
foreach ($rel in @("database\schema.sql", "database\seed\core.sql")) {
    $sql = Get-Content (Join-Path $root $rel) -Raw
    $bad = [regex]::Match($sql, '(?m)^\\(?:un)?restrict\b')
    Assert-That ("{0} es compatible con psql 16.6" -f $rel) (-not $bad.Success) $bad.Value
}

Write-Host ""
if ($script:failed -eq 0) {
    Write-Host "Instalador Windows: todo correcto." -ForegroundColor Green
    exit 0
}
Write-Host ("{0} comprobaciones fallidas." -f $script:failed) -ForegroundColor Red
exit 1
