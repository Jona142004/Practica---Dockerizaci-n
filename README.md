# Pedidos de cafetería

API REST de una práctica de sistemas distribuidos. Permite crear pedidos,
consultar su estado y repetir un envío sin duplicar el pedido. FastAPI define las
rutas, Pydantic valida los datos y Uvicorn recibe las solicitudes HTTP. En Docker,
los pedidos se guardan en PostgreSQL y la API corre con varias réplicas detrás de
un proxy nginx.

## Levantar todo con Docker (un solo comando)

Necesitas **Docker Desktop** (Windows o macOS) o Docker Engine con Compose v2.
Desde la carpeta del repositorio recién clonado:

```powershell
docker compose up -d --build
```

No hace falta crear un `.env` ni ningún paso previo. La primera vez tarda unos
minutos porque descarga las imágenes base y construye las propias. Para ver si
ya está listo:

```powershell
docker compose ps
```

Cuando `api` y `proxy` digan **(healthy)**, abre **http://localhost:8080**. Esa es
la única puerta de entrada: la página, la API REST (`/pedidos`, `/estadisticas`,
`/docs`) y el WebSocket de avisos (`/ws`) pasan por el proxy.

| Servicio | Qué es | Redes | Puerto publicado |
| --- | --- | --- | --- |
| `proxy` | nginx sin root; reparte entre las réplicas de la API | frontal | **8080** |
| `api` (2 réplicas) | FastAPI: REST, WebSocket y cliente TCP de cocina | frontal, interna | no |
| `cocina` | Servidor TCP de cocina (caja y facturación) | interna | no |
| `db` | PostgreSQL 18 con los pedidos (volumen `datos-db`) | interna | no |
| `secretos` | Crea la contraseña de la base en el primer arranque y termina | ninguna | no |

### Cambios habituales

Todo se configura con variables de entorno (ver `.env.example`). Para cambiar
algo, copia `.env.example` como `.env`, edítalo y vuelve a ejecutar
`docker compose up -d`; Compose recrea solo lo que cambió.

- **Puerto de entrada:** `PUERTO=9090` → la app queda en `http://localhost:9090`.
- **Réplicas de la API:** `API_REPLICAS=3`. También sirve
  `docker compose up -d --scale api=3`. nginx detecta las réplicas nuevas en
  unos 5 segundos, sin reiniciarse.
- **Demora de cocina:** `COCINA_DEMORA=5` (segundos por pedido).
- **Pedidos en memoria:** `ALMACEN=memoria` (solo para mostrar qué pasa al
  escalar sin base de datos; lo normal es `postgres`).

Desde PowerShell también puedes cambiar una variable solo para un comando:
`$env:PUERTO = "9090"; docker compose up -d`.

### Apagar y datos

```powershell
docker compose down      # quita contenedores y redes; los pedidos se conservan
docker compose down -v   # además borra los volúmenes: pedidos y contraseña
```

La contraseña de PostgreSQL no está en el repositorio: el contenedor `secretos`
la genera en el primer arranque y la guarda en el volumen `secretos`. Para verla:
`docker compose exec db cat /run/secretos/db_password`. Si prefieres fijarla,
ponla en `DB_PASSWORD` del `.env` **antes** del primer arranque.

### Evidencias del despliegue

Los scripts de `scripts\` generan las evidencias en `docs\evidencias\` (el sistema
debe estar construido):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\evidencia-1-replicas.ps1
powershell -ExecutionPolicy Bypass -File scripts\evidencia-2-persistencia.ps1
powershell -ExecutionPolicy Bypass -File scripts\evidencia-3-red-interna.ps1
powershell -ExecutionPolicy Bypass -File scripts\evidencia-4-caidas.ps1
```

## Desarrollo sin Docker en Windows PowerShell

Esta forma usa los pedidos en memoria (sin la variable `ALMACEN`) y sirve para
programar y correr las pruebas.


Necesitas **Python 3.13** disponible como `python`. La instalación de dependencias
requiere acceso al índice de paquetes que usa pip. Abre PowerShell en la raíz
del proyecto, donde están `requirements.txt` y la carpeta `app`:

```powershell
python --version
python -m venv .venv
.\.venv\Scripts\pip.exe install -r requirements.txt
.\.venv\Scripts\uvicorn.exe app.main:app
```

Uvicorn escucha en **`http://127.0.0.1:8000`**. Si el puerto está ocupado,
puedes arrancar en el **8001** y usar ese puerto también en `$api`:

```powershell
.\.venv\Scripts\uvicorn.exe app.main:app --port 8001
```

Para detener tu servidor, pulsa `Ctrl+C` en la ventana donde lo arrancaste.
La opción `--reload` es útil al desarrollar. Reinicia la aplicación al detectar
cambios en el código y borra los pedidos y las claves guardados en memoria.

## Arrancar el servicio de cocina TCP

Cocina es un proceso aparte que recibe los pedidos por TCP, registra el cobro
en caja y emite la factura. En otra ventana de PowerShell, desde la raíz:

```powershell
.\.venv\Scripts\python.exe -m cocina.servidor --puerto 9000 --demora 2
```

`--demora` son los segundos que tarda en preparar cada pedido. Detenlo con
`Ctrl+C`. Al arrancar, la API registra el cliente TCP y envía cada pedido
nuevo a cocina en segundo plano: el pedido pasa de `pendiente` a `en_cocina`
y luego a `listo` (con `factura` y `cobro`). Si cocina no está encendida, el
pedido queda en `error_cocina` con el motivo en `error` y la API sigue
funcionando. La API lo busca en `127.0.0.1:9000` y espera como máximo 5 s; se
puede cambiar con las variables `COCINA_HOST`, `COCINA_PUERTO` y
`COCINA_TIEMPO_ESPERA` antes de arrancar Uvicorn. El protocolo está descrito
en el [ADR de sockets TCP](docs/adr-sockets-tcp.md).

## Crear, consultar y repetir un pedido

En otra ventana de PowerShell ejecuta el bloque completo. Conserva la misma
clave y el mismo cuerpo durante el reintento:

```powershell
$api = 'http://127.0.0.1:8000'
curl.exe -i "$api/health"

$solicitud = @{
    Method = 'Post'
    ContentType = 'application/json'
    Headers = @{ 'Idempotency-Key' = [guid]::NewGuid().ToString() }
    Body = '{"cliente":"Ana","productos":[{"nombre":"Cafe","cantidad":2,"precio":"2.50"}]}'
}

$alta = iwr "$api/pedidos" @solicitud -UseBasicParsing
$pedido = $alta.Content | ConvertFrom-Json
$alta.StatusCode
$pedido

$consulta = iwr "$api/pedidos/$($pedido.id)" -UseBasicParsing
$consulta | Select-Object StatusCode, Content

$reintento = iwr "$api/pedidos" @solicitud -UseBasicParsing
$reintento.StatusCode
($reintento.Content | ConvertFrom-Json).id -eq $pedido.id
```

| Operación | Resultado esperado |
| --- | --- |
| `GET /health` | `200` con `{"status":"ok"}` |
| Crear con clave nueva | `201`, ID nuevo, estado `pendiente` y total `"5.00"` en el ejemplo |
| Consultar el ID creado | `200` con el pedido y su último estado guardado |
| Conectar a `/ws` por WebSocket | Conexión aceptada. Cuando cocina deja un pedido `listo`, recibe `{"id": ..., "estado": "listo"}` |
| `GET /estadisticas` | `200` con `pedidos_listos` e `importe_total` de los pedidos en `listo` |
| `GET /pedidos` | `200` con la lista de pedidos guardados, en orden de creación |
| Repetir la clave y los mismos datos validados | `200` con el mismo ID. La comparación del ejemplo imprime `True` |
| Reusar la clave con datos válidos distintos | `409` |
| Consultar un ID inexistente | `404` |
| Omitir la clave, enviarla en blanco o enviar datos inválidos | `422` |

Genera una clave nueva al crear otro pedido. Cada pedido requiere un cliente y
al menos un producto con nombre, cantidad entera entre 1 y 2 147 483 647 y
precio unitario positivo. El precio admite hasta diez dígitos enteros y dos
decimales. Usa texto como `"2.50"` para enviarlo con precisión. Los importes de
la respuesta son texto con dos decimales. La comparación usa los datos
validados. `"2.50"` y `2.5` representan el mismo precio. Cambiar el orden de
los productos sí cambia los datos. Consulta el contrato en `/docs` o
`/openapi.json` en el mismo puerto.

La API también sirve una página web en `http://127.0.0.1:8000/`. Su formulario
crea un pedido de un producto con `POST /pedidos` y una clave nueva por envío.
La lista usa `GET /pedidos` y se recarga tras crear o con el botón
**Actualizar**. Está en `app/pagina.py` y usa solo HTML, CSS y JavaScript del
navegador.

## Alcance y límites

- La variable `ALMACEN` decide dónde se guardan los pedidos y las claves de
  idempotencia (`app/almacen.py`). Con `postgres` (lo que usa Docker) sobreviven
  a los reinicios y todas las réplicas comparten los mismos datos. Sin la
  variable, o con `memoria`, se pierden al detener Uvicorn y cada proceso tiene
  los suyos.
- La caja y la numeración de facturas de cocina siguen en memoria: al
  reiniciar cocina, la numeración vuelve a `F-00001`.
- La API está conectada con el servicio de cocina TCP (`cocina/`), que
  registra caja y facturación. Cuando cocina deja un pedido `listo`, la API
  lo avisa por WebSocket a la página web, que también muestra las
  estadísticas.
- `app/main.py` registra el cliente de cocina en el arranque (`lifespan`). Las
  pruebas arrancan Uvicorn con `lifespan="off"` y registran sus propios
  sustitutos o una cocina de prueba en un puerto libre.

## Contratos para integrar

La API guarda el pedido y su clave antes de programar, en segundo plano,
`app.state.procesar_pedido(pedido_id)`. La tarea se programa solo al crear.
Si el procesador lanza una excepción, la API guarda `error_cocina`, salvo
cuando el estado ya es `listo`.

| Módulo | Acuerdo pendiente con el equipo |
| --- | --- |
| Cocina TCP | Integrado. `app/main.py` registra `app.state.procesar_pedido = crear_procesador(almacen, al_listo=...)` al arrancar. Estados: `pendiente` → `en_cocina` → `listo` (con `factura` y `cobro`) o `error_cocina` (con `error`). Cada cambio de estado es una operación corta del almacén; la llamada de red queda fuera. |
| Avisos WebSocket | `app/avisos.py` expone `ws://127.0.0.1:8000/ws` y `manager = ConnectionManager()` con `conectar`, `desconectar` y `broadcast(mensaje)`. Integrado con cocina: el procesador llama a `avisar_pedido_listo` desde su hilo después de guardar `listo`, y se envía `{"id": ..., "estado": "listo"}`. Con PostgreSQL, ese aviso se publica con `NOTIFY` y cada réplica lo reenvía a sus páginas (`LISTEN`). La página muestra un aviso. Ver el [ADR de WebSockets](docs/adr-websockets.md). Guardar `listo` antes de enviar el aviso. `crear_procesador` acepta `al_listo(pedido)`, que se llama después de guardar `listo`; si lanza una excepción, se registra en el log y el pedido sigue `listo`. |
| Cliente web | Página básica integrada en `GET /` (mismo origen, sin CORS). Conservar el ID para consultar y la clave con el cuerpo para reintentar. Recibe los avisos por `/ws`. La API aún no configura CORS para clientes en otro origen. |
| Estadísticas | `GET /estadisticas` lee el almacén (memoria o PostgreSQL) y devuelve `{"pedidos_listos": n, "importe_total": "x.yy"}`: cuenta los pedidos con `estado` igual a `"listo"` y suma su campo `total` con `Decimal`. La página lo muestra y lo recarga junto con la lista. |

## Pruebas y documentos

Desde la raíz del proyecto:

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
```

- [Evidencia de la prueba de pedido duplicado](docs/prueba-pedido-duplicado.md)
- [Evidencia de la prueba de cocina detenida](docs/prueba-cocina-detenida.md)
- [Evidencia de la prueba de cliente WebSocket desconectado](docs/prueba-cliente-desconectado.md)
- [Mapa de microservicios](docs/mapa-microservicios.md)
- [ADR de sockets TCP](docs/adr-sockets-tcp.md)
- [ADR de WebSockets](docs/adr-websockets.md)
- [ADR comparativo: TCP y WebSockets frente a las alternativas](docs/adr-comparativo.md)
- [Escenarios de calidad y mediciones](docs/escenarios-calidad.md)
- [Contexto C4](docs/contexto-c4.md)
- [ADR provisional de REST](docs/adr-rest.md)
- [ADR de dónde vive el estado y qué base de datos usamos](docs/adr-estado-y-base-de-datos.md)
- [ADR de qué servicios se exponen y cómo se organizan las redes](docs/adr-exposicion-y-redes.md)
- [ADR de qué servicios escalan tal como están y cuáles no](docs/adr-escalado.md)
- [Bitácora](docs/bitacora-ia.md)
