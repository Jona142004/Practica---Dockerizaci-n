# Funciones que comparten los scripts de evidencias. No se ejecuta solo:
# cada script lo carga con  . "$PSScriptRoot\comun.ps1"
#
# Funciona en Windows PowerShell 5.1 y en PowerShell 7.

$ErrorActionPreference = 'Stop'
# UTF-8 sin BOM para leer y escribir texto con tildes.
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)

# Carpeta raíz del repositorio (la de docker-compose.yml).
$Raiz = Split-Path -Parent $PSScriptRoot
Set-Location $Raiz

# Lee una variable como lo hace Compose: primero la de la sesión, luego el .env.
function Leer-Variable([string]$Nombre, [string]$PorDefecto) {
    $valor = [Environment]::GetEnvironmentVariable($Nombre)
    if ($valor) { return $valor }
    $archivoEnv = Join-Path $Raiz '.env'
    if (Test-Path $archivoEnv) {
        foreach ($linea in Get-Content $archivoEnv) {
            if ($linea -match "^\s*$Nombre\s*=\s*(\S+)\s*$") { return $Matches[1] }
        }
    }
    return $PorDefecto
}

$Puerto = Leer-Variable 'PUERTO' '8080'
$Base = "http://localhost:$Puerto"
$Demora = [double](Leer-Variable 'COCINA_DEMORA' '2')

# ---------------------------------------------------------------- archivo de salida

$CarpetaEvidencias = Join-Path $Raiz 'docs\evidencias'
New-Item -ItemType Directory -Force -Path $CarpetaEvidencias | Out-Null
$Utf8 = New-Object System.Text.UTF8Encoding($false)

function Iniciar-Evidencia([string]$Archivo, [string]$Titulo, [string]$Script) {
    $script:Salida = Join-Path $CarpetaEvidencias $Archivo
    $version = (docker version --format '{{.Server.Version}}' 2>$null)
    $encabezado = @(
        "# $Titulo",
        '',
        "Generado con ``scripts\$Script`` el $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss').",
        "Equipo: $env:COMPUTERNAME · Docker Engine $version · proxy en $Base",
        ''
    ) -join "`n"
    [IO.File]::WriteAllText($script:Salida, "$encabezado`n", $Utf8)
    Write-Host "Escribiendo $script:Salida" -ForegroundColor Cyan
}

function Anotar([string]$Texto = '') {
    Write-Host $Texto
    [IO.File]::AppendAllText($script:Salida, "$Texto`n", $Utf8)
}

function Titulo([string]$Texto) {
    Anotar ''
    Anotar "## $Texto"
    Anotar ''
}

# Ejecuta un comando (casi siempre docker) y guarda el comando y su salida.
function Ejecutar([string]$Comando) {
    $anterior = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $salida = (Invoke-Expression "$Comando 2>&1") | ForEach-Object { "$_" } | Out-String
    } finally {
        $ErrorActionPreference = $anterior
    }
    Anotar '```text'
    Anotar "> $Comando"
    Anotar $salida.TrimEnd()
    Anotar '```'
}

# Lanza un comando de docker sin esperar a que termine.
function Lanzar([string]$Argumentos) {
    $info = New-Object System.Diagnostics.ProcessStartInfo('docker', $Argumentos)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    Anotar "(en paralelo) docker $Argumentos"
    return [System.Diagnostics.Process]::Start($info)
}

function Tabla([object[]]$Filas, [string[]]$Columnas) {
    Anotar ('| ' + ($Columnas -join ' | ') + ' |')
    Anotar ('|' + (($Columnas | ForEach-Object { ' --- ' }) -join '|') + '|')
    foreach ($fila in $Filas) {
        $celdas = foreach ($c in $Columnas) { "$($fila.$c)" }
        Anotar ('| ' + ($celdas -join ' | ') + ' |')
    }
}

# ---------------------------------------------------------------- Docker

# Espera a que todas las réplicas de la API y el proxy estén "healthy".
function Esperar-Sistema([int]$Segundos = 180) {
    $limite = (Get-Date).AddSeconds($Segundos)
    do {
        $estados = @(docker compose ps --format '{{.Service}} {{.Health}}' 2>$null)
        $api = @($estados | Where-Object { $_ -like 'api *' })
        $sanas = @($api | Where-Object { $_ -match '\shealthy$' })
        $proxy = @($estados | Where-Object { $_ -match '^proxy\shealthy$' })
        if ($api.Count -gt 0 -and $sanas.Count -eq $api.Count -and $proxy.Count -eq 1) {
            Start-Sleep -Seconds 6   # nginx vuelve a consultar el DNS cada 5 s
            $script:Replicas = Mapa-Replicas
            return
        }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $limite)
    throw "El sistema no quedó sano en $Segundos s. Revisa: docker compose ps"
}

# Espera a que un contenedor con healthcheck quede "healthy".
function Esperar-Contenedor([string]$Nombre, [int]$Segundos = 90) {
    $limite = (Get-Date).AddSeconds($Segundos)
    do {
        $salud = docker inspect -f '{{.State.Health.Status}}' $Nombre 2>$null
        if ($salud -eq 'healthy') { return }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $limite)
    throw "$Nombre no quedó sano en $Segundos s"
}

# IP de cada réplica -> nombre del contenedor, para leer la cabecera X-Replica.
function Mapa-Replicas {
    $mapa = @{}
    foreach ($id in @(docker compose ps -q api)) {
        $info = docker inspect -f '{{.Name}}|{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' $id
        $partes = $info -split '\|'
        foreach ($ip in ($partes[1] -split ' ' | Where-Object { $_ })) {
            $mapa[$ip] = $partes[0].TrimStart('/')
        }
    }
    return $mapa
}

function Nombre-Replica([string]$Direccion) {
    if (-not $Direccion) { return '-' }
    $nombres = foreach ($d in ($Direccion -split ',')) {
        $ip = ($d.Trim() -replace ':\d+$', '')
        if ($script:Replicas -and $script:Replicas.ContainsKey($ip)) { $script:Replicas[$ip] } else { $d.Trim() }
    }
    return ($nombres -join ' -> ')
}

# ---------------------------------------------------------------- HTTP

Add-Type -AssemblyName System.Net.Http
$script:Http = New-Object System.Net.Http.HttpClient
$script:Http.Timeout = [TimeSpan]::FromSeconds(15)

# Petición al proxy. Nunca lanza error: devuelve código 0 si no hubo respuesta.
function Pedir([string]$Metodo, [string]$Ruta, $Cuerpo = $null, [string]$Clave = '') {
    $mensaje = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::new($Metodo), "$Base$Ruta")
    if ($null -ne $Cuerpo) {
        $json = $Cuerpo | ConvertTo-Json -Depth 6 -Compress
        $mensaje.Content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, 'application/json')
    }
    if ($Clave) { $mensaje.Headers.Add('Idempotency-Key', $Clave) }
    $reloj = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $respuesta = $script:Http.SendAsync($mensaje).GetAwaiter().GetResult()
        $texto = $respuesta.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        $valores = $null
        $replica = ''
        if ($respuesta.Headers.TryGetValues('X-Replica', [ref]$valores)) { $replica = ($valores -join ',') }
        $datos = $null
        try { $datos = $texto | ConvertFrom-Json } catch { $datos = $texto }
        return [pscustomobject]@{
            Codigo = [int]$respuesta.StatusCode; Replica = (Nombre-Replica $replica)
            Datos = $datos; Ms = $reloj.ElapsedMilliseconds; Error = ''
        }
    } catch {
        $causa = $_.Exception
        while ($causa.InnerException) { $causa = $causa.InnerException }
        return [pscustomobject]@{ Codigo = 0; Replica = '-'; Datos = $null; Ms = $reloj.ElapsedMilliseconds; Error = $causa.Message }
    }
}

function Pedido-De([string]$Cliente) {
    return @{ cliente = $Cliente; productos = @(@{ nombre = 'Cafe'; cantidad = 2; precio = '2.50' }) }
}

function Nueva-Clave { return [guid]::NewGuid().ToString() }

# Espera a que cada pedido salga de pendiente/en_cocina. Devuelve id -> pedido.
function Esperar-Estados([string[]]$Ids, [int]$Segundos = 30) {
    $finales = @{}
    $limite = (Get-Date).AddSeconds($Segundos)
    do {
        foreach ($id in $Ids) {
            if ($finales.ContainsKey($id)) { continue }
            $r = Pedir 'GET' "/pedidos/$id"
            if ($r.Codigo -eq 200 -and $r.Datos.estado -in @('listo', 'error_cocina')) { $finales[$id] = $r.Datos }
        }
        if ($finales.Count -eq $Ids.Count) { break }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $limite)
    foreach ($id in $Ids) {
        if (-not $finales.ContainsKey($id)) {
            $r = Pedir 'GET' "/pedidos/$id"
            $finales[$id] = if ($r.Codigo -eq 200) { $r.Datos } else { [pscustomobject]@{ estado = "GET $($r.Codigo)" } }
        }
    }
    return $finales
}

# ¿Se puede abrir una conexión TCP a ese puerto de esta máquina?
function Probar-Puerto([int]$Numero) {
    $cliente = New-Object System.Net.Sockets.TcpClient
    try {
        $tarea = $cliente.ConnectAsync('127.0.0.1', $Numero)
        $abierto = $tarea.Wait(1500) -and $cliente.Connected
    } catch {
        $abierto = $false
    } finally {
        $cliente.Close()
    }
    return $abierto
}

# Consulta SQL dentro del contenedor de la base (psql por socket local, sin contraseña).
function Consultar-Base([string]$Sql) {
    $usuario = Leer-Variable 'DB_USUARIO' 'campusbite'
    $nombre = Leer-Variable 'DB_NOMBRE' 'campusbite'
    $anterior = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $salida = & docker compose exec -T db psql -U $usuario -d $nombre -c $Sql 2>&1 | ForEach-Object { "$_" } | Out-String
    } finally {
        $ErrorActionPreference = $anterior
    }
    Anotar '```text'
    Anotar "> psql: $Sql"
    Anotar $salida.TrimEnd()
    Anotar '```'
}
