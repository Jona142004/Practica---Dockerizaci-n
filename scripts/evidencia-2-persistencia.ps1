# Evidencia 2: los pedidos siguen ahí después de bajar el sistema (los
# contenedores y las redes se eliminan) y volver a levantarlo.
#
#     powershell -ExecutionPolicy Bypass -File scripts\evidencia-2-persistencia.ps1
#
# Resultado: docs\evidencias\2-persistencia.md

. "$PSScriptRoot\comun.ps1"

Iniciar-Evidencia '2-persistencia.md' 'Evidencia 2: los pedidos sobreviven a docker compose down y up' 'evidencia-2-persistencia.ps1'

Titulo 'Sistema encendido con PostgreSQL'
Ejecutar 'docker compose up -d'
Esperar-Sistema

Anotar 'Se crean 3 pedidos y se espera a que cocina los prepare.'
Anotar ''
$ids = @()
for ($i = 1; $i -le 3; $i++) {
    $r = Pedir 'POST' '/pedidos' (Pedido-De "Persistencia $i") (Nueva-Clave)
    if ($r.Datos.id) { $ids += $r.Datos.id }
}
$antes = Esperar-Estados $ids (([int]$Demora * 3) + 15)
$filas = foreach ($id in $ids) {
    [pscustomobject]@{ Pedido = $id; Cliente = $antes[$id].cliente; Estado = $antes[$id].estado; Factura = $antes[$id].factura }
}
Tabla $filas @('Pedido', 'Cliente', 'Estado', 'Factura')
$estadAntes = Pedir 'GET' '/estadisticas'
Anotar ''
Anotar "Estadísticas antes de bajar: $($estadAntes.Datos | ConvertTo-Json -Compress)"

Titulo 'Bajar el sistema: se eliminan contenedores y redes'
Ejecutar 'docker compose down'
Ejecutar 'docker compose ps -a'
Anotar ''
Anotar 'Los volúmenes no se borran con `down` (solo con `down -v`):'
Anotar ''
Ejecutar 'docker volume ls --filter label=com.docker.compose.project=campusbite'

Titulo 'Volver a levantar'
Anotar 'En la salida se ve el orden de arranque: cada servicio espera a que sus dependencias estén sanas (Waiting / Healthy).'
Anotar ''
Ejecutar 'docker compose up -d'
Esperar-Sistema

Titulo 'Los mismos pedidos, consultados después de levantar'
$filas = foreach ($id in $ids) {
    $r = Pedir 'GET' "/pedidos/$id"
    [pscustomobject]@{
        Pedido = $id; Respuesta = $r.Codigo; 'Réplica' = $r.Replica
        Estado = $r.Datos.estado; Factura = $r.Datos.factura
        'Igual que antes' = (($r.Datos.estado -eq $antes[$id].estado) -and ($r.Datos.factura -eq $antes[$id].factura))
    }
}
Tabla $filas @('Pedido', 'Respuesta', 'Réplica', 'Estado', 'Factura', 'Igual que antes')
$estadDespues = Pedir 'GET' '/estadisticas'
Anotar ''
Anotar "Estadísticas después de levantar: $($estadDespues.Datos | ConvertTo-Json -Compress)"

Titulo 'Un pedido nuevo después del reinicio'
Anotar 'Cocina también se reinició. Su caja y su numeración de facturas viven en memoria (no en la base de datos).'
Anotar ''
$nuevo = Pedir 'POST' '/pedidos' (Pedido-De 'Despues del reinicio') (Nueva-Clave)
if ($nuevo.Datos.id) {
    $final = Esperar-Estados @($nuevo.Datos.id) (([int]$Demora * 2) + 10)
    $pedido = $final[$nuevo.Datos.id]
    Anotar "Pedido $($nuevo.Datos.id): estado $($pedido.estado), factura $($pedido.factura)"
} else {
    Anotar "No se pudo crear el pedido: $($nuevo.Codigo) $($nuevo.Error)"
}
Anotar ''
Anotar 'Números de factura que aparecen en más de un pedido de la base:'
Anotar ''
Consultar-Base 'SELECT factura, count(*) AS pedidos, min(creado_en) AS primero, max(creado_en) AS ultimo FROM pedidos WHERE factura IS NOT NULL GROUP BY factura HAVING count(*) > 1 ORDER BY factura'

Write-Host "`nListo: $script:Salida" -ForegroundColor Green
