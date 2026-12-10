# More News — ejecuta install.ps1 en un proceso aparte y deja un marcador de fin.
#
# Lo llama el instalador para poder mostrar el progreso mientras corre la
# configuracion (PostgreSQL, migraciones y servicios). Escribe:
#   <ProgressFile>       porcentaje|texto   (lo actualiza install.ps1)
#   <ProgressFile>.done  codigo de salida
param(
    [Parameter(Mandatory = $true)][string]$AppDir,
    [Parameter(Mandatory = $true)][string]$ProgressFile
)

$ErrorActionPreference = 'Stop'
$done = "$ProgressFile.done"
Remove-Item -LiteralPath $done -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $ProgressFile -Force -ErrorAction SilentlyContinue

$code = 1
try {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $install = Join-Path $PSScriptRoot 'install.ps1'
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -AppDir "{1}" -ProgressFile "{2}"' -f $install, $AppDir, $ProgressFile
    $child = Start-Process -FilePath $ps -ArgumentList $argLine -PassThru -Wait -WindowStyle Hidden
    $code = [int]$child.ExitCode
} catch {
    try {
        [System.IO.File]::WriteAllText($ProgressFile, "0|Error al iniciar la configuracion: $($_.Exception.Message)", (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}
[System.IO.File]::WriteAllText($done, [string]$code, (New-Object System.Text.ASCIIEncoding))
exit $code
