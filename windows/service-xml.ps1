# More News — generacion del XML de WinSW de cada servicio.
#
# Vive aparte de install.ps1 para poder probarlo sin registrar servicios ni
# tocar la maquina: windows\tests\service-xml.tests.ps1 lo carga con . (dot
# sourcing) y comprueba el XML resultante.

function XmlEscape([string]$s) {
    if ($null -eq $s) { return "" }
    return [System.Security.SecurityElement]::Escape($s)
}

# Select-MoreNewsServiceEnv filtra el entorno que recibe un servicio.
#   - Solo el API (y el servicio de voz) necesitan SECRET_KEY (firma de los
#     JWT) y TTS_API_KEY: el resto de servicios no deben poder leerlos.
#   - Solo el API recibe MORENEWS_ENV_FILE, la ruta de reparacion manual al fichero
#     de configuracion; los workers lo obtienen todo del XML de WinSW.
function Select-MoreNewsServiceEnv {
    param(
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Map,
        [switch]$AllowSecrets,
        [string]$EnvFile = ""
    )

    $pairs = [ordered]@{}
    foreach ($k in $Map.Keys) { $pairs[$k] = [string]$Map[$k] }

    if ($AllowSecrets) {
        if ($EnvFile) { $pairs["MORENEWS_ENV_FILE"] = $EnvFile }
    } else {
        $pairs.Remove('SECRET_KEY')
        $pairs.Remove('TTS_API_KEY')
        $pairs.Remove('MORENEWS_ENV_FILE')
    }
    return $pairs
}

# New-MoreNewsServiceXml construye el XML de WinSW.
#   -Env        diccionario ordenado nombre -> valor (se escribe como <env>)
#   -Account    cuenta de servicio; vacio o LocalSystem = sin <serviceaccount>
function New-MoreNewsServiceXml {
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [string]$Description = "",
        [Parameter(Mandatory = $true)][string]$Exe,
        [string]$Arguments = "",
        [Parameter(Mandatory = $true)][string]$WorkDir,
        [Parameter(Mandatory = $true)][string]$LogsDir,
        [System.Collections.IDictionary]$Env = @{},
        [string]$Account = ""
    )

    $envXml = ($Env.Keys | ForEach-Object {
        '    <env name="{0}" value="{1}"/>' -f (XmlEscape $_), (XmlEscape ([string]$Env[$_]))
    }) -join "`r`n"

    $accountXml = ""
    if ($Account -and $Account -ne 'LocalSystem') {
        # Cuenta de servicio: las cuentas integradas (NetworkService, LocalService)
        # no usan contrasena. WinSW 2.12 puede ignorar este bloque y dejar el
        # servicio como LocalSystem; install.ps1 verifica la cuenta real con
        # sc.exe despues de registrarlo y la corrige.
        $accountXml = @"
    <serviceaccount>
        <username>$(XmlEscape $Account)</username>
        <allowservicelogon>true</allowservicelogon>
    </serviceaccount>
"@
    }

    return @"
<service>
    <id>$Id</id>
    <name>$Id</name>
    <description>$(XmlEscape $Description)</description>
    <executable>$(XmlEscape $Exe)</executable>
    <arguments>$(XmlEscape $Arguments)</arguments>
    <workingdirectory>$(XmlEscape $WorkDir)</workingdirectory>
    <startmode>Automatic</startmode>
    <stoptimeout>20sec</stoptimeout>
    <depend>MoreNewsPostgres</depend>
    <onfailure action="restart" delay="10 sec"/>
    <logpath>$(XmlEscape $LogsDir)</logpath>
    <log mode="roll-by-size">
        <sizeThreshold>10240</sizeThreshold>
        <keepFiles>5</keepFiles>
    </log>
$accountXml
$envXml
</service>
"@
}
