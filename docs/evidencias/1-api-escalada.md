# Evidencia 1: API escalada, con pedidos en memoria y en PostgreSQL

Generado con `scripts\evidencia-1-replicas.ps1` el 2026-11-30 14:01:40.
Equipo: MSI · Docker Engine 29.5.3 · proxy en http://localhost:8080

Réplicas de la API: 2. Demora de cocina: 2 s.

## Arranque con ALMACEN=memoria

```text
> docker compose up -d
 Container campusbite-cocina-1 Running 
 Container campusbite-db-1 Running 
 Container campusbite-api-2 Recreate 
 Container campusbite-api-1 Recreate 
 Container campusbite-api-2 Recreated 
 Container campusbite-api-1 Recreated 
 Container campusbite-proxy-1 Running 
 Container campusbite-secretos-1 Starting 
 Container campusbite-secretos-1 Started 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-db-1 Waiting 
 Container campusbite-cocina-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-db-1 Healthy 
 Container campusbite-cocina-1 Healthy 
 Container campusbite-api-2 Starting 
 Container campusbite-api-2 Started 
 Container campusbite-api-1 Starting 
 Container campusbite-api-1 Started 
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Healthy 
 Container campusbite-api-1 Healthy
```

## Pedidos en memoria (ALMACEN=memoria)

```text
> docker compose ps api
NAME               IMAGE                  COMMAND                  SERVICE   CREATED          STATUS                    PORTS
campusbite-api-1   campusbite/api:local   "uvicorn app.main:app"   api       14 seconds ago   Up 10 seconds (healthy)   8000/tcp
campusbite-api-2   campusbite/api:local   "uvicorn app.main:app"   api       14 seconds ago   Up 11 seconds (healthy)   8000/tcp
```
### Crear pedidos y consultarlos

Se crean 4 pedidos y cada uno se consulta 4 veces por el proxy.

| Pedido | POST (réplica) | GET (réplica) |
| --- | --- | --- |
| 2e9ed2af | 201 (campusbite-api-2) | 200 (campusbite-api-2), 404 (campusbite-api-1), 200 (campusbite-api-2), 404 (campusbite-api-1) |
| b0e11647 | 201 (campusbite-api-2) | 404 (campusbite-api-1), 200 (campusbite-api-2), 404 (campusbite-api-1), 200 (campusbite-api-2) |
| 6f86e59f | 201 (campusbite-api-1) | 404 (campusbite-api-2), 200 (campusbite-api-1), 404 (campusbite-api-2), 200 (campusbite-api-1) |
| 9d78e846 | 201 (campusbite-api-2) | 404 (campusbite-api-1), 200 (campusbite-api-2), 404 (campusbite-api-1), 200 (campusbite-api-2) |

### Reintentos con la misma Idempotency-Key

El mismo pedido se envía 4 veces con la misma clave, como haría un cliente que reintenta.

| Intento | Respuesta | Réplica | ID devuelto |
| --- | --- | --- | --- |
| 1 | 201 | campusbite-api-1 | d1cd097e |
| 2 | 201 | campusbite-api-2 | 0e571835 |
| 3 | 200 | campusbite-api-1 | d1cd097e |
| 4 | 200 | campusbite-api-2 | 0e571835 |

IDs distintos para la misma clave: **2**

### Lista de pedidos y estadísticas según la réplica

| Consulta | GET /pedidos (réplica) | GET /estadisticas (réplica) |
| --- | --- | --- |
| 1 | 4 pedidos (campusbite-api-2) | 2 listos, 10.00 (campusbite-api-1) |
| 2 | 4 pedidos (campusbite-api-2) | 2 listos, 10.00 (campusbite-api-1) |
| 3 | 4 pedidos (campusbite-api-2) | 2 listos, 10.00 (campusbite-api-1) |
| 4 | 4 pedidos (campusbite-api-2) | 2 listos, 10.00 (campusbite-api-1) |

### Avisos WebSocket

Se abren 4 páginas (WebSocket por el proxy), se crean 4 pedidos y se cuenta qué avisos de "pedido listo" recibe cada página.

```text
> docker compose cp --index 1 scripts/avisos_ws.py api:/tmp/avisos_ws.py
 campusbite-api-1 Copying scripts/avisos_ws.py to campusbite-api-1:/tmp/avisos_ws.py
 campusbite-api-1 Copied scripts/avisos_ws.py to campusbite-api-1:/tmp/avisos_ws.py
```
```text
> docker compose exec -T --index 1 api python /tmp/avisos_ws.py 4 4 7 campusbite-api-1
Pedidos creados: 4
  c33cf175  entró por campusbite-api-1
  edffbae9  entró por campusbite-api-2
  4870f267  entró por campusbite-api-1
  9ed6b8af  entró por campusbite-api-2
Páginas abiertas: 4
  página 1: conectada a campusbite-api-1, recibió 2 de 4 avisos
  página 2: conectada a campusbite-api-2, recibió 2 de 4 avisos
  página 3: conectada a campusbite-api-1, recibió 2 de 4 avisos
  página 4: conectada a campusbite-api-2, recibió 2 de 4 avisos
```

## Arranque con ALMACEN=postgres

```text
> docker compose up -d
 Container campusbite-cocina-1 Running 
 Container campusbite-db-1 Running 
 Container campusbite-api-1 Recreate 
 Container campusbite-api-2 Recreate 
 Container campusbite-api-2 Recreated 
 Container campusbite-api-1 Recreated 
 Container campusbite-proxy-1 Running 
 Container campusbite-secretos-1 Starting 
 Container campusbite-secretos-1 Started 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-db-1 Waiting 
 Container campusbite-cocina-1 Waiting 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-cocina-1 Healthy 
 Container campusbite-secretos-1 Exited 
 Container campusbite-db-1 Healthy 
 Container campusbite-api-1 Starting 
 Container campusbite-api-1 Started 
 Container campusbite-api-2 Starting 
 Container campusbite-api-2 Started 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Healthy 
 Container campusbite-api-2 Healthy
```

## Pedidos en PostgreSQL (ALMACEN=postgres)

```text
> docker compose ps api
NAME               IMAGE                  COMMAND                  SERVICE   CREATED          STATUS                    PORTS
campusbite-api-1   campusbite/api:local   "uvicorn app.main:app"   api       13 seconds ago   Up 10 seconds (healthy)   8000/tcp
campusbite-api-2   campusbite/api:local   "uvicorn app.main:app"   api       13 seconds ago   Up 10 seconds (healthy)   8000/tcp
```
### Crear pedidos y consultarlos

Se crean 4 pedidos y cada uno se consulta 4 veces por el proxy.

| Pedido | POST (réplica) | GET (réplica) |
| --- | --- | --- |
| 77f6d7e3 | 201 (campusbite-api-2) | 200 (campusbite-api-1), 200 (campusbite-api-2), 200 (campusbite-api-1), 200 (campusbite-api-2) |
| 87d51b1b | 201 (campusbite-api-1) | 200 (campusbite-api-2), 200 (campusbite-api-1), 200 (campusbite-api-2), 200 (campusbite-api-1) |
| 17d8ead6 | 201 (campusbite-api-2) | 200 (campusbite-api-1), 200 (campusbite-api-2), 200 (campusbite-api-1), 200 (campusbite-api-2) |
| 20f2d036 | 201 (campusbite-api-1) | 200 (campusbite-api-2), 200 (campusbite-api-1), 200 (campusbite-api-2), 200 (campusbite-api-1) |

### Reintentos con la misma Idempotency-Key

El mismo pedido se envía 4 veces con la misma clave, como haría un cliente que reintenta.

| Intento | Respuesta | Réplica | ID devuelto |
| --- | --- | --- | --- |
| 1 | 201 | campusbite-api-2 | e961baf6 |
| 2 | 200 | campusbite-api-2 | e961baf6 |
| 3 | 200 | campusbite-api-1 | e961baf6 |
| 4 | 200 | campusbite-api-2 | e961baf6 |

IDs distintos para la misma clave: **1**

### Lista de pedidos y estadísticas según la réplica

| Consulta | GET /pedidos (réplica) | GET /estadisticas (réplica) |
| --- | --- | --- |
| 1 | 61 pedidos (campusbite-api-1) | 45 listos, 205.25 (campusbite-api-2) |
| 2 | 61 pedidos (campusbite-api-1) | 45 listos, 205.25 (campusbite-api-2) |
| 3 | 61 pedidos (campusbite-api-1) | 45 listos, 205.25 (campusbite-api-2) |
| 4 | 61 pedidos (campusbite-api-1) | 45 listos, 205.25 (campusbite-api-2) |

### Avisos WebSocket

Se abren 4 páginas (WebSocket por el proxy), se crean 4 pedidos y se cuenta qué avisos de "pedido listo" recibe cada página.

```text
> docker compose cp --index 1 scripts/avisos_ws.py api:/tmp/avisos_ws.py
 campusbite-api-1 Copying scripts/avisos_ws.py to campusbite-api-1:/tmp/avisos_ws.py
 campusbite-api-1 Copied scripts/avisos_ws.py to campusbite-api-1:/tmp/avisos_ws.py
```
```text
> docker compose exec -T --index 1 api python /tmp/avisos_ws.py 4 4 7 campusbite-api-1
Pedidos creados: 4
  cb732409  entró por campusbite-api-1
  b15fab77  entró por campusbite-api-2
  73e51dd6  entró por campusbite-api-1
  46a63e83  entró por campusbite-api-2
Páginas abiertas: 4
  página 1: conectada a campusbite-api-1, recibió 4 de 4 avisos
  página 2: conectada a campusbite-api-2, recibió 4 de 4 avisos
  página 3: conectada a campusbite-api-1, recibió 4 de 4 avisos
  página 4: conectada a campusbite-api-2, recibió 4 de 4 avisos
```
