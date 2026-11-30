# Evidencia 1: la API con varias réplicas detrás del proxy, primero con los
# pedidos en memoria (como en la práctica anterior) y después en PostgreSQL.
#
# Uso, desde la carpeta del repositorio y con el sistema ya construido
# (docker compose up -d --build):
#
#     powershell -ExecutionPolicy Bypass -File scripts\evidencia-1-replicas.ps1
#
# Resultado: docs\evidencias\1-api-escalada.md

. "$PSScriptRoot\comun.ps1"

function Probar-Replicas([string]$Modo) {
    Titulo "Pedidos en $Modo"
    Ejecutar 'docker compose ps api'

    Anotar '### Crear pedidos y consultarlos'
    Anotar ''
    Anotar 'Se crean 4 pedidos y cada uno se consulta 4 veces por el proxy.'
    Anotar ''
    $filas = @()
    for ($i = 1; $i -le 4; $i++) {
        $creado = Pedir 'POST' '/pedidos' (Pedido-De "Replicas $i") (Nueva-Clave)
        if (-not $creado.Datos.id) {
            $filas += [pscustomobject]@{ Pedido = '-'; 'POST (réplica)' = "$($creado.Codigo) $($creado.Error)"; 'GET (réplica)' = '-' }
            continue
        }
        $consultas = for ($j = 1; $j -le 4; $j++) {
            $leido = Pedir 'GET' "/pedidos/$($creado.Datos.id)"
            "$($leido.Codigo) ($($leido.Replica))"
        }
        $filas += [pscustomobject]@{
            Pedido = $creado.Datos.id.Substring(0, 8)
            'POST (réplica)' = "$($creado.Codigo) ($($creado.Replica))"
            'GET (réplica)' = ($consultas -join ', ')
        }
    }
    Tabla $filas @('Pedido', 'POST (réplica)', 'GET (réplica)')

    Anotar ''
    Anotar '### Reintentos con la misma Idempotency-Key'
    Anotar ''
    Anotar 'El mismo pedido se envía 4 veces con la misma clave, como haría un cliente que reintenta.'
    Anotar ''
    $clave = Nueva-Clave
    $filas = @()
    for ($i = 1; $i -le 4; $i++) {
        $r = Pedir 'POST' '/pedidos' (Pedido-De 'Reintento') $clave
        $id = if ($r.Datos.id) { $r.Datos.id.Substring(0, 8) } else { '-' }
        $filas += [pscustomobject]@{ Intento = $i; Respuesta = $r.Codigo; 'Réplica' = $r.Replica; 'ID devuelto' = $id }
    }
    Tabla $filas @('Intento', 'Respuesta', 'Réplica', 'ID devuelto')
    $distintos = @($filas | Where-Object { $_.'ID devuelto' -ne '-' } | Select-Object -ExpandProperty 'ID devuelto' -Unique)
    Anotar ''
    Anotar "IDs distintos para la misma clave: **$($distintos.Count)**"

    Start-Sleep -Seconds ([int]$Demora + 2)
    Anotar ''
    Anotar '### Lista de pedidos y estadísticas según la réplica'
    Anotar ''
    $filas = @()
    for ($i = 1; $i -le 4; $i++) {
        $lista = Pedir 'GET' '/pedidos'
        $estad = Pedir 'GET' '/estadisticas'
        $filas += [pscustomobject]@{
            Consulta = $i
            'GET /pedidos (réplica)' = "$(@($lista.Datos).Count) pedidos ($($lista.Replica))"
            'GET /estadisticas (réplica)' = "$($estad.Datos.pedidos_listos) listos, $($estad.Datos.importe_total) ($($estad.Replica))"
        }
    }
    Tabla $filas @('Consulta', 'GET /pedidos (réplica)', 'GET /estadisticas (réplica)')

    Anotar ''
    Anotar '### Avisos WebSocket'
    Anotar ''
    Anotar 'Se abren 4 páginas (WebSocket por el proxy), se crean 4 pedidos y se cuenta qué avisos de "pedido listo" recibe cada página.'
    Anotar ''
    $espera = [int]$Demora + 5
    Ejecutar 'docker compose cp --index 1 scripts/avisos_ws.py api:/tmp/avisos_ws.py'
    Ejecutar "docker compose exec -T --index 1 api python /tmp/avisos_ws.py 4 4 $espera campusbite-api-1"
}

Iniciar-Evidencia '1-api-escalada.md' 'Evidencia 1: API escalada, con pedidos en memoria y en PostgreSQL' 'evidencia-1-replicas.ps1'
$replicas = Leer-Variable 'API_REPLICAS' '2'
Anotar "Réplicas de la API: $replicas. Demora de cocina: $Demora s."

# 1) Pedidos en memoria: cada réplica tiene su propio diccionario.
$env:ALMACEN = 'memoria'
Titulo 'Arranque con ALMACEN=memoria'
Ejecutar 'docker compose up -d'
Esperar-Sistema
Probar-Replicas 'memoria (ALMACEN=memoria)'

# 2) Pedidos en PostgreSQL: todas las réplicas comparten la tabla.
$env:ALMACEN = 'postgres'
Titulo 'Arranque con ALMACEN=postgres'
Ejecutar 'docker compose up -d'
Esperar-Sistema
Probar-Replicas 'PostgreSQL (ALMACEN=postgres)'

Remove-Item Env:ALMACEN
Write-Host "`nListo: $script:Salida" -ForegroundColor Green
