# Evidencia 4: contenedores que se detienen o se caen mientras se crean pedidos

Generado con `scripts\evidencia-4-caidas.ps1` el 2026-11-30 13:58:44.
Equipo: MSI · Docker Engine 29.5.3 · proxy en http://localhost:8080

```text
> docker compose up -d
 Container campusbite-cocina-1 Running 
 Container campusbite-db-1 Running 
 Container campusbite-api-1 Running 
 Container campusbite-api-2 Running 
 Container campusbite-proxy-1 Running 
 Container campusbite-secretos-1 Starting 
 Container campusbite-secretos-1 Started 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-db-1 Waiting 
 Container campusbite-cocina-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-cocina-1 Healthy 
 Container campusbite-db-1 Healthy 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Healthy 
 Container campusbite-api-2 Healthy
```
```text
> docker compose ps
NAME                  IMAGE                      COMMAND                  SERVICE   CREATED          STATUS                    PORTS
campusbite-api-1      campusbite/api:local       "uvicorn app.main:app"   api       58 seconds ago   Up 53 seconds (healthy)   8000/tcp
campusbite-api-2      campusbite/api:local       "uvicorn app.main:app"   api       58 seconds ago   Up 53 seconds (healthy)   8000/tcp
campusbite-cocina-1   campusbite/cocina:local    "python -m cocina.se…"   cocina    58 seconds ago   Up 57 seconds (healthy)   9000/tcp
campusbite-db-1       postgres:18.7-alpine3.24   "docker-entrypoint.s…"   db        58 seconds ago   Up 56 seconds (healthy)   5432/tcp
campusbite-proxy-1    campusbite/proxy:local     "/docker-entrypoint.…"   proxy     57 seconds ago   Up 50 seconds (healthy)   0.0.0.0:8080->8080/tcp, [::]:8080->8080/tcp
```

## A. Se detiene una réplica de la API (docker stop)

docker stop envía SIGTERM: Uvicorn termina lo que estaba haciendo y se apaga.
(en paralelo) docker stop campusbite-api-1

| N | Respuesta | Réplica | ms | Pedido |
| --- | --- | --- | --- | --- |
| 1 | 201 | campusbite-api-1 | 128 | 02c10c6c |
| 2 | 201 | campusbite-api-2 | 12 | a9636cd9 |
| 3 | 201 | campusbite-api-1 | 11 | dde9c80f |
| 4 | 201 | campusbite-api-2 | 13 | dce2c9d5 |
| 5 | 201 | campusbite-api-1 | 13 | 219d9ba3 |
| 6 | 201 | campusbite-api-2 | 11 | 1432655d |
| 7 | 201 | campusbite-api-2 | 11 | 79755b4e |
| 8 | 201 | campusbite-api-2 | 10 | 4d4c6f12 |
| 9 | 201 | campusbite-api-2 | 9 | fb69bddf |
| 10 | 201 | campusbite-api-2 | 10 | c6e17a5a |
| 11 | 201 | campusbite-api-2 | 9 | 7e8a150d |
| 12 | 201 | campusbite-api-2 | 9 | 294dd252 |
| 13 | 201 | campusbite-api-2 | 8 | 05738405 |
| 14 | 201 | campusbite-api-2 | 11 | f57bb1e2 |

Estado de esos pedidos 23 s después (o antes, si todos terminaron):

| Pedido | Estado | Factura | Error |
| --- | --- | --- | --- |
| 02c10c6c | listo | F-00002 |  |
| a9636cd9 | listo | F-00003 |  |
| dde9c80f | listo | F-00004 |  |
| dce2c9d5 | listo | F-00005 |  |
| 219d9ba3 | en_cocina |  |  |
| 1432655d | listo | F-00007 |  |
| 79755b4e | listo | F-00008 |  |
| 4d4c6f12 | listo | F-00009 |  |
| fb69bddf | listo | F-00010 |  |
| c6e17a5a | listo | F-00011 |  |
| 7e8a150d | listo | F-00012 |  |
| 294dd252 | listo | F-00013 |  |
| 05738405 | listo | F-00014 |  |
| f57bb1e2 | listo | F-00015 |  |

Resumen: listo: 13, en_cocina: 1
```text
> docker compose ps api
NAME               IMAGE                  COMMAND                  SERVICE   CREATED              STATUS                        PORTS
campusbite-api-2   campusbite/api:local   "uvicorn app.main:app"   api       About a minute ago   Up About a minute (healthy)   8000/tcp
```
```text
> docker start campusbite-api-1
campusbite-api-1
```

## B. Se mata una réplica de la API (docker kill)

docker kill envía SIGKILL: el proceso muere en el acto, con los pedidos que tenía a medio procesar.
(en paralelo) docker kill campusbite-api-1

| N | Respuesta | Réplica | ms | Pedido |
| --- | --- | --- | --- | --- |
| 1 | 201 | campusbite-api-2 | 10 | 307ffeee |
| 2 | 201 | campusbite-api-1 | 13 | f284fdbd |
| 3 | 201 | campusbite-api-2 | 10 | 9cd7a84a |
| 4 | 201 | campusbite-api-1 | 9 | 1b9a9638 |
| 5 | 201 | campusbite-api-2 | 10 | 17d4901e |
| 6 | 201 | campusbite-api-2 | 9 | f79d48ff |
| 7 | sin respuesta (A task was canceled.) | - | 15037 | - |
| 8 | 201 | campusbite-api-2 | 46 | 01154574 |
| 9 | 201 | campusbite-api-2 | 12 | 7c4596f6 |
| 10 | 201 | campusbite-api-2 | 8 | 3e10bd1c |
| 11 | 201 | campusbite-api-2 | 9 | 84bcba67 |
| 12 | 201 | campusbite-api-2 | 9 | c586b597 |
| 13 | 201 | campusbite-api-2 | 8 | e2e1041a |
| 14 | 201 | campusbite-api-2 | 8 | 3deac032 |

Estado de esos pedidos 23 s después (o antes, si todos terminaron):

| Pedido | Estado | Factura | Error |
| --- | --- | --- | --- |
| 307ffeee | listo | F-00016 |  |
| f284fdbd | en_cocina |  |  |
| 9cd7a84a | listo | F-00018 |  |
| 1b9a9638 | en_cocina |  |  |
| 17d4901e | listo | F-00020 |  |
| f79d48ff | listo | F-00021 |  |
| 01154574 | listo | F-00022 |  |
| 7c4596f6 | listo | F-00023 |  |
| 3e10bd1c | listo | F-00024 |  |
| 84bcba67 | listo | F-00025 |  |
| c586b597 | listo | F-00026 |  |
| e2e1041a | listo | F-00027 |  |
| 3deac032 | listo | F-00028 |  |

Resumen: listo: 11, en_cocina: 2
```text
> docker compose ps api
NAME               IMAGE                  COMMAND                  SERVICE   CREATED         STATUS                   PORTS
campusbite-api-2   campusbite/api:local   "uvicorn app.main:app"   api       2 minutes ago   Up 2 minutes (healthy)   8000/tcp
```
Un contenedor detenido con docker stop o docker kill no se reinicia solo: Docker lo cuenta como parada manual.
```text
> docker start campusbite-api-1
campusbite-api-1
```

## C. Se detiene cocina

(en paralelo) docker stop campusbite-cocina-1

| N | Respuesta | Réplica | ms | Pedido |
| --- | --- | --- | --- | --- |
| 1 | 201 | campusbite-api-2 | 10 | 9f029336 |
| 2 | 201 | campusbite-api-1 | 14 | db7fd528 |
| 3 | 201 | campusbite-api-2 | 11 | 190c5d7f |
| 4 | 201 | campusbite-api-1 | 10 | 014def5c |
| 5 | 201 | campusbite-api-2 | 20 | 2ba4ea72 |
| 6 | 201 | campusbite-api-1 | 11 | 503fe1d9 |
| 7 | 201 | campusbite-api-2 | 9 | a0089676 |
| 8 | 201 | campusbite-api-1 | 9 | 8051edc2 |
| 9 | 201 | campusbite-api-2 | 10 | 15a895ab |
| 10 | 201 | campusbite-api-1 | 10 | 758c4d4e |

Estado de esos pedidos 23 s después (o antes, si todos terminaron):

| Pedido | Estado | Factura | Error |
| --- | --- | --- | --- |
| 9f029336 | error_cocina |  | Cocina cerró la conexión sin responder |
| db7fd528 | error_cocina |  | Cocina cerró la conexión sin responder |
| 190c5d7f | error_cocina |  | Cocina cerró la conexión sin responder |
| 014def5c | error_cocina |  | Cocina cerró la conexión sin responder |
| 2ba4ea72 | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |
| 503fe1d9 | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |
| a0089676 | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |
| 8051edc2 | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |
| 15a895ab | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |
| 758c4d4e | error_cocina |  | No se pudo conectar con cocina en cocina:9000 (gaierror) |

Resumen: error_cocina: 10
```text
> docker compose logs --tail 6 api
api-2  |         f"No se pudo conectar con cocina en {host}:{puerto} ({type(error).__name__})"
api-1  |     resultado = _intercambiar(mensaje, host, puerto, tiempo_espera)
api-2  |     ) from error
api-1  |   File "/srv/app/cliente_cocina.py", line 86, in _intercambiar
api-1  |     raise CocinaNoDisponible(
api-2  | app.cliente_cocina.CocinaNoDisponible: No se pudo conectar con cocina en cocina:9000 (gaierror)
api-1  |         f"No se pudo conectar con cocina en {host}:{puerto} ({type(error).__name__})"
api-2  | INFO:     172.19.0.4:60716 - "GET /pedidos/a0089676-4c65-409a-8440-f45fd3eef97e HTTP/1.1" 200 OK
api-2  | INFO:     172.19.0.4:60716 - "GET /pedidos/15a895ab-7e8f-4b3c-ba74-2d92999557ea HTTP/1.1" 200 OK
api-2  | INFO:     172.19.0.4:60716 - "GET /pedidos/758c4d4e-17e8-463d-b627-bbc8a799c881 HTTP/1.1" 200 OK
api-1  |     ) from error
api-1  | app.cliente_cocina.CocinaNoDisponible: No se pudo conectar con cocina en cocina:9000 (gaierror)
```
```text
> docker start campusbite-cocina-1
campusbite-cocina-1
```
```text
> docker compose ps cocina
NAME                  IMAGE                     COMMAND                  SERVICE   CREATED         STATUS                   PORTS
campusbite-cocina-1   campusbite/cocina:local   "python -m cocina.se…"   cocina    2 minutes ago   Up 4 seconds (healthy)   9000/tcp
```

## D. Se detiene la base de datos

Sin base, la API espera hasta 5 s una conexión y responde 503.
(en paralelo) docker stop campusbite-db-1

| N | Respuesta | Réplica | ms | Pedido |
| --- | --- | --- | --- | --- |
| 1 | 201 | campusbite-api-2 | 18 | 0375b935 |
| 2 | 201 | campusbite-api-1 | 10 | 6ad75fb3 |
| 3 | 201 | campusbite-api-2 | 10 | e9996646 |
| 4 | 503 | campusbite-api-1 | 5006 | - |
| 5 | 503 | campusbite-api-1 | 5005 | - |
| 6 | 503 | campusbite-api-2 | 5006 | - |
```text
> docker compose logs --tail 8 api
api-1  |         f"couldn't get a connection after {timeout:.2f} sec"
api-2  |         f"couldn't get a connection after {timeout:.2f} sec"
api-2  |     ) from None
api-2  | psycopg_pool.PoolTimeout: couldn't get a connection after 5.00 sec
api-2  | 2026-11-30 19:00:58,826 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-2  | 2026-11-30 19:00:58,936 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-2  | 2026-11-30 19:00:59,295 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-2  | 2026-11-30 19:00:59,351 WARNING [app.main] Base de datos no disponible: couldn't get a connection after 5.00 sec
api-2  | INFO:     172.19.0.4:56770 - "POST /pedidos HTTP/1.1" 503 Service Unavailable
api-1  |     ) from None
api-1  | psycopg_pool.PoolTimeout: couldn't get a connection after 5.00 sec
api-1  | INFO:     172.19.0.4:51458 - "GET /health HTTP/1.1" 200 OK
api-1  | 2026-11-30 19:00:58,179 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-1  | 2026-11-30 19:00:58,456 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-1  | 2026-11-30 19:00:59,138 WARNING [psycopg.pool] error connecting in 'pool-1': failed to resolve host 'db': [Errno -2] Name or service not known
api-1  | 2026-11-30 19:00:59,232 WARNING [app.almacen] Se cortó la escucha de avisos (failed to resolve host 'db': [Errno -2] Name or service not known); reintento en 2 s
```
```text
> docker start campusbite-db-1
campusbite-db-1
```

Estado de esos pedidos 23 s después (o antes, si todos terminaron):

| Pedido | Estado | Factura | Error |
| --- | --- | --- | --- |
| 0375b935 | en_cocina |  |  |
| 6ad75fb3 | en_cocina |  |  |
| e9996646 | en_cocina |  |  |

Resumen: en_cocina: 3

Pedido nuevo con la base de vuelta, sin reiniciar la API: 201 (campusbite-api-2)
```text
> psql: SELECT application_name, count(*) AS conexiones FROM pg_stat_activity WHERE datname = current_database() GROUP BY 1 ORDER BY 1
      application_name       | conexiones 
-----------------------------+------------
 campusbite-api-72f1e94f5aca |          4
 campusbite-api-bf3469de5702 |          4
 psql                        |          1
(3 rows)
```

## E. Un proceso se cae solo y Docker lo levanta

Se mata con SIGKILL el proceso de Uvicorn desde dentro del contenedor (no es una parada manual de Docker).

```text
> docker inspect -f 'Reinicios de {{.Name}} antes: {{.RestartCount}}' campusbite-api-1
Reinicios de /campusbite-api-1 antes: 0
```
```text
> docker compose exec -T --index 1 api python -c "import os, signal; [os.kill(int(p), signal.SIGKILL) for p in os.listdir('/proc') if p.isdigit() and open('/proc/' + p + '/stat').read().rsplit(')', 1)[1].split()[1] == '1']"

```
```text
> docker compose ps api
NAME               IMAGE                  COMMAND                  SERVICE   CREATED         STATUS                            PORTS
campusbite-api-1   campusbite/api:local   "uvicorn app.main:app"   api       3 minutes ago   Up 2 seconds (health: starting)   8000/tcp
campusbite-api-2   campusbite/api:local   "uvicorn app.main:app"   api       3 minutes ago   Up 3 minutes (healthy)            8000/tcp
```
```text
> docker inspect -f 'Reinicios de {{.Name}} después: {{.RestartCount}}  estado: {{.State.Status}}  salud: {{.State.Health.Status}}' campusbite-api-1
Reinicios de /campusbite-api-1 después: 1  estado: running  salud: healthy
```

GET /health por el proxy después del reinicio: 200 (campusbite-api-2)
