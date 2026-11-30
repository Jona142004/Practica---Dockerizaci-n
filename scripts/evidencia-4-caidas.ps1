# Evidencia 4: qué pasa si se detiene un contenedor mientras se crean pedidos,
# y cómo Docker levanta solo un contenedor que se cae.
#
#     powershell -ExecutionPolicy Bypass -File scripts\evidencia-4-caidas.ps1
#
# Resultado: docs\evidencias\4-caidas.md (tarda unos 4 minutos).

. "$PSScriptRoot\comun.ps1"

# Crea pedidos seguidos y, al llegar al pedido $EnPedido, lanza $Accion sin
# esperar a que termine. Al final muestra en qué estado quedó cada pedido.
function Pedidos-Con-Caida([string]$Accion, [int]$Total, [int]$EnPedido, [int]$PausaMs = 400) {
    $filas = @()
    $ids = @()
    $proceso = $null
    for ($i = 1; $i -le $Total; $i++) {
        if ($i -eq $EnPedido) { $proceso = Lanzar $Accion }
        $r = Pedir 'POST' '/pedidos' (Pedido-De "Caida $i") (Nueva-Clave)
        $id = '-'
        if ($r.Datos.id) { $ids += $r.Datos.id; $id = $r.Datos.id.Substring(0, 8) }
        $respuesta = if ($r.Codigo -gt 0) { "$($r.Codigo)" } else { "sin respuesta ($($r.Error))" }
        $filas += [pscustomobject]@{ N = $i; Respuesta = $respuesta; 'Réplica' = $r.Replica; ms = $r.Ms; Pedido = $id }
        Start-Sleep -Milliseconds $PausaMs
    }
    if ($proceso) { $proceso.WaitForExit(60000) | Out-Null }
    Anotar ''
    Tabla $filas @('N', 'Respuesta', 'Réplica', 'ms', 'Pedido')
    return $ids
}

function Estados-Finales([string[]]$Ids, [int]$Segundos) {
    if ($Ids.Count -eq 0) { Anotar ''; Anotar 'No se creó ningún pedido.'; return }
    $finales = Esperar-Estados $Ids $Segundos
    Anotar ''
    Anotar "Estado de esos pedidos $Segundos s después (o antes, si todos terminaron):"
    Anotar ''
    $filas = foreach ($id in $Ids) {
        [pscustomobject]@{ Pedido = $id.Substring(0, 8); Estado = $finales[$id].estado; Factura = $finales[$id].factura; Error = $finales[$id].error }
    }
    Tabla $filas @('Pedido', 'Estado', 'Factura', 'Error')
    $resumen = ($filas | Group-Object Estado | ForEach-Object { "$($_.Name): $($_.Count)" }) -join ', '
    Anotar ''
    Anotar "Resumen: $resumen"
}

Iniciar-Evidencia '4-caidas.md' 'Evidencia 4: contenedores que se detienen o se caen mientras se crean pedidos' 'evidencia-4-caidas.ps1'
Ejecutar 'docker compose up -d'
Esperar-Sistema
Ejecutar 'docker compose ps'
$espera = ([int]$Demora * 4) + 15

Titulo 'A. Se detiene una réplica de la API (docker stop)'
Anotar 'docker stop envía SIGTERM: Uvicorn termina lo que estaba haciendo y se apaga.'
$ids = Pedidos-Con-Caida 'stop campusbite-api-1' 14 5
Estados-Finales $ids $espera
Ejecutar 'docker compose ps api'
Ejecutar 'docker start campusbite-api-1'
Esperar-Sistema

Titulo 'B. Se mata una réplica de la API (docker kill)'
Anotar 'docker kill envía SIGKILL: el proceso muere en el acto, con los pedidos que tenía a medio procesar.'
$ids = Pedidos-Con-Caida 'kill campusbite-api-1' 14 5
Estados-Finales $ids $espera
Ejecutar 'docker compose ps api'
Anotar 'Un contenedor detenido con docker stop o docker kill no se reinicia solo: Docker lo cuenta como parada manual.'
Ejecutar 'docker start campusbite-api-1'
Esperar-Sistema

Titulo 'C. Se detiene cocina'
$ids = Pedidos-Con-Caida 'stop campusbite-cocina-1' 10 4
Estados-Finales $ids $espera
Ejecutar 'docker compose logs --tail 6 api'
Ejecutar 'docker start campusbite-cocina-1'
Esperar-Contenedor 'campusbite-cocina-1'
Ejecutar 'docker compose ps cocina'

Titulo 'D. Se detiene la base de datos'
Anotar 'Sin base, la API espera hasta 5 s una conexión y responde 503.'
$ids = Pedidos-Con-Caida 'stop campusbite-db-1' 6 3
Ejecutar 'docker compose logs --tail 8 api'
Ejecutar 'docker start campusbite-db-1'
Esperar-Contenedor 'campusbite-db-1'
Estados-Finales $ids $espera
$despues = Pedir 'POST' '/pedidos' (Pedido-De 'Con la base de vuelta') (Nueva-Clave)
Anotar ''
Anotar "Pedido nuevo con la base de vuelta, sin reiniciar la API: $($despues.Codigo) ($($despues.Replica))"
Consultar-Base 'SELECT application_name, count(*) AS conexiones FROM pg_stat_activity WHERE datname = current_database() GROUP BY 1 ORDER BY 1'

Titulo 'E. Un proceso se cae solo y Docker lo levanta'
Anotar 'Se mata con SIGKILL el proceso de Uvicorn desde dentro del contenedor (no es una parada manual de Docker).'
Anotar ''
Ejecutar "docker inspect -f 'Reinicios de {{.Name}} antes: {{.RestartCount}}' campusbite-api-1"
Ejecutar "docker compose exec -T --index 1 api python -c `"import os, signal; [os.kill(int(p), signal.SIGKILL) for p in os.listdir('/proc') if p.isdigit() and open('/proc/' + p + '/stat').read().rsplit(')', 1)[1].split()[1] == '1']`""
Start-Sleep -Seconds 2
Ejecutar 'docker compose ps api'
Esperar-Sistema
Ejecutar "docker inspect -f 'Reinicios de {{.Name}} después: {{.RestartCount}}  estado: {{.State.Status}}  salud: {{.State.Health.Status}}' campusbite-api-1"
$salud = Pedir 'GET' '/health'
Anotar ''
Anotar "GET /health por el proxy después del reinicio: $($salud.Codigo) ($($salud.Replica))"

Write-Host "`nListo: $script:Salida" -ForegroundColor Green
