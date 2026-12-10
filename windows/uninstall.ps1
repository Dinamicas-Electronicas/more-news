# More News — desinstalacion de los servicios de Windows.
#
# Para y elimina los servicios de More News (incluidos los workers) y
# desregistra PostgreSQL. NO borra C:\ProgramData\MoreNews: la base de datos, la
# configuracion y los logs se conservan a proposito.

param(
    [Parameter(Mandatory = $true)][string]$AppDir
)

$ErrorActionPreference = "Continue"

$DataDir     = Join-Path $env:ProgramData "MoreNews"
$PgBin       = Join-Path $AppDir "pgsql\bin"
$AppServices = @("MoreNewsTTS", "MoreNewsTranslator", "MoreNewsEmbeddings", "MoreNewsNER", "MoreNewsLangdetect",
                 "MoreNewsEventClustering", "MoreNewsWiki", "MoreNewsTopics", "MoreNewsDiscovery", "MoreNewsScraper",
                 "MoreNewsIngestor", "MoreNewsServer")

# Servicios de la aplicacion (todos menos PostgreSQL): parar y borrar.
Get-Service -Name $AppServices -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Host "== Deteniendo y eliminando $($_.Name)"
    Stop-Service -Name $_.Name -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500
    & sc.exe delete $_.Name | Out-Null
}

# PostgreSQL
$pg = Get-Service -Name "MoreNewsPostgres" -ErrorAction SilentlyContinue
if ($pg) {
    Write-Host "== Deteniendo y desregistrando MoreNewsPostgres"
    Stop-Service -Name "MoreNewsPostgres" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    & sc.exe delete "MoreNewsPostgres" | Out-Null
    Start-Sleep -Seconds 1
}
if (Test-Path (Join-Path $PgBin "pg_ctl.exe")) {
    & (Join-Path $PgBin "pg_ctl.exe") unregister -N "MoreNewsPostgres" 2>$null | Out-Null
}

Write-Host "== Listo. Los datos siguen en $DataDir"
