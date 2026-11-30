# Evidencia 3: solo el proxy se puede usar desde fuera; la base, cocina y las
# réplicas de la API no responden desde tu máquina ni desde la red del proxy.
#
#     powershell -ExecutionPolicy Bypass -File scripts\evidencia-3-red-interna.ps1
#
# Resultado: docs\evidencias\3-red-interna.md

. "$PSScriptRoot\comun.ps1"

Iniciar-Evidencia '3-red-interna.md' 'Evidencia 3: los servicios internos no responden desde fuera' 'evidencia-3-red-interna.ps1'

Ejecutar 'docker compose up -d'
Esperar-Sistema

Titulo 'Puertos publicados'
Anotar 'Columna PORTS: solo el proxy publica un puerto en la máquina.'
Anotar ''
Ejecutar 'docker compose ps'
Ejecutar 'docker compose port proxy 8080'
Ejecutar 'docker compose port db 5432'

Titulo 'Desde esta máquina (fuera de Docker)'
$apiPuerto = [int](Leer-Variable 'API_PUERTO' '8000')
$cocinaPuerto = [int](Leer-Variable 'COCINA_PUERTO' '9000')
$filas = foreach ($p in @(
        @{ Servicio = 'proxy'; Puerto = [int]$Puerto },
        @{ Servicio = 'api'; Puerto = $apiPuerto },
        @{ Servicio = 'cocina'; Puerto = $cocinaPuerto },
        @{ Servicio = 'db'; Puerto = 5432 })) {
    [pscustomobject]@{ Servicio = $p.Servicio; Puerto = "localhost:$($p.Puerto)"; 'Acepta conexión' = (Probar-Puerto $p.Puerto) }
}
Tabla $filas @('Servicio', 'Puerto', 'Acepta conexión')
Anotar ''
Anotar 'Si un puerto interno saliera True, revisa si otro programa de tu máquina lo usa: `netstat -ano | findstr :5432`.'
$salud = Pedir 'GET' '/health'
Anotar ''
Anotar "GET $Base/health por el proxy: $($salud.Codigo) ($($salud.Replica))"

Titulo 'Desde el contenedor del proxy (solo está en la red frontal)'
Anotar 'Para el proxy, los nombres db y cocina no existen: están en otra red.'
Anotar ''
Ejecutar "docker compose exec -T proxy wget -q -T 3 -O /dev/null http://db:5432"
Ejecutar "docker compose exec -T proxy wget -q -T 3 -O /dev/null http://cocina:$cocinaPuerto"
Ejecutar "docker compose exec -T proxy wget -q -T 3 -O - http://api:$apiPuerto/health"

Titulo 'Desde una réplica de la API (está en las dos redes)'
Anotar 'La API es el único servicio que llega a la base y a cocina.'
Anotar ''
Ejecutar "docker compose exec -T --index 1 api python -c `"import socket; socket.create_connection(('db', 5432), 3); print('api -> db:5432 conecta')`""
Ejecutar "docker compose exec -T --index 1 api python -c `"import socket; socket.create_connection(('cocina', $cocinaPuerto), 3); print('api -> cocina conecta')`""

Titulo 'La red interna tampoco sale a internet'
Ejecutar "docker network inspect campusbite_interna --format 'interna: Internal={{.Internal}}  contenedores: {{range .Containers}}{{.Name}} {{end}}'"
Ejecutar "docker network inspect campusbite_frontal --format 'frontal: Internal={{.Internal}}  contenedores: {{range .Containers}}{{.Name}} {{end}}'"
Ejecutar "docker compose exec -T cocina python -c `"import urllib.request; urllib.request.urlopen('http://example.com', timeout=5); print('cocina salió a internet')`""

Write-Host "`nListo: $script:Salida" -ForegroundColor Green
