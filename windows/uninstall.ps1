# RSS2 — desinstalacion de los servicios de Windows.
#
# Para y elimina los servicios de RSS2 (incluidos los workers) y
# desregistra PostgreSQL. NO borra C:\ProgramData\RSS2: la base de datos, la
# configuracion y los logs se conservan a proposito.

param(
    [Parameter(Mandatory = $true)][string]$AppDir
)

$ErrorActionPreference = "Continue"

$DataDir     = Join-Path $env:ProgramData "RSS2"
$PgBin       = Join-Path $AppDir "pgsql\bin"
$AppServices = @("RSS2TTS", "RSS2Translator", "RSS2Embeddings", "RSS2NER", "RSS2Langdetect",
                 "RSS2EventClustering", "RSS2Wiki", "RSS2Topics", "RSS2Discovery", "RSS2Scraper",
                 "RSS2Ingestor", "RSS2Server")

# Servicios de la aplicacion (todos menos PostgreSQL): parar y borrar.
Get-Service -Name $AppServices -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Host "== Deteniendo y eliminando $($_.Name)"
    Stop-Service -Name $_.Name -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    & sc.exe delete $_.Name | Out-Null
}

# PostgreSQL
$pg = Get-Service -Name "RSS2Postgres" -ErrorAction SilentlyContinue
if ($pg) {
    Write-Host "== Deteniendo y desregistrando RSS2Postgres"
    Stop-Service -Name "RSS2Postgres" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    & sc.exe delete "RSS2Postgres" | Out-Null
    Start-Sleep -Seconds 1
}
if (Test-Path (Join-Path $PgBin "pg_ctl.exe")) {
    & (Join-Path $PgBin "pg_ctl.exe") unregister -N "RSS2Postgres" 2>$null | Out-Null
}

Write-Host "== Listo. Los datos siguen en $DataDir"
