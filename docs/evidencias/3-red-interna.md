# Evidencia 3: los servicios internos no responden desde fuera

Generado con `scripts\evidencia-3-red-interna.ps1` el 2026-11-30 13:58:16.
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
 Container campusbite-db-1 Healthy 
 Container campusbite-cocina-1 Healthy 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Healthy 
 Container campusbite-api-2 Healthy
```

## Puertos publicados

Columna PORTS: solo el proxy publica un puerto en la máquina.

```text
> docker compose ps
NAME                  IMAGE                      COMMAND                  SERVICE   CREATED          STATUS                    PORTS
campusbite-api-1      campusbite/api:local       "uvicorn app.main:app"   api       31 seconds ago   Up 25 seconds (healthy)   8000/tcp
campusbite-api-2      campusbite/api:local       "uvicorn app.main:app"   api       31 seconds ago   Up 25 seconds (healthy)   8000/tcp
campusbite-cocina-1   campusbite/cocina:local    "python -m cocina.se…"   cocina    31 seconds ago   Up 29 seconds (healthy)   9000/tcp
campusbite-db-1       postgres:18.7-alpine3.24   "docker-entrypoint.s…"   db        31 seconds ago   Up 28 seconds (healthy)   5432/tcp
campusbite-proxy-1    campusbite/proxy:local     "/docker-entrypoint.…"   proxy     30 seconds ago   Up 22 seconds (healthy)   0.0.0.0:8080->8080/tcp, [::]:8080->8080/tcp
```
```text
> docker compose port proxy 8080
0.0.0.0:8080
```
```text
> docker compose port db 5432
invalid IP:0
```

## Desde esta máquina (fuera de Docker)

| Servicio | Puerto | Acepta conexión |
| --- | --- | --- |
| proxy | localhost:8080 | True |
| api | localhost:8000 | False |
| cocina | localhost:9000 | False |
| db | localhost:5432 | False |

Si un puerto interno saliera True, revisa si otro programa de tu máquina lo usa: `netstat -ano | findstr :5432`.

GET http://localhost:8080/health por el proxy: 200 (campusbite-api-2)

## Desde el contenedor del proxy (solo está en la red frontal)

Para el proxy, los nombres db y cocina no existen: están en otra red.

```text
> docker compose exec -T proxy wget -q -T 3 -O /dev/null http://db:5432
wget: bad address 'db:5432'
```
```text
> docker compose exec -T proxy wget -q -T 3 -O /dev/null http://cocina:9000
wget: bad address 'cocina:9000'
```
```text
> docker compose exec -T proxy wget -q -T 3 -O - http://api:8000/health
{"status":"ok"}
```

## Desde una réplica de la API (está en las dos redes)

La API es el único servicio que llega a la base y a cocina.

```text
> docker compose exec -T --index 1 api python -c "import socket; socket.create_connection(('db', 5432), 3); print('api -> db:5432 conecta')"
api -> db:5432 conecta
```
```text
> docker compose exec -T --index 1 api python -c "import socket; socket.create_connection(('cocina', 9000), 3); print('api -> cocina conecta')"
api -> cocina conecta
```

## La red interna tampoco sale a internet

```text
> docker network inspect campusbite_interna --format 'interna: Internal={{.Internal}}  contenedores: {{range .Containers}}{{.Name}} {{end}}'
interna: Internal=true  contenedores: campusbite-cocina-1 campusbite-api-2 campusbite-db-1 campusbite-api-1
```
```text
> docker network inspect campusbite_frontal --format 'frontal: Internal={{.Internal}}  contenedores: {{range .Containers}}{{.Name}} {{end}}'
frontal: Internal=false  contenedores: campusbite-api-2 campusbite-proxy-1 campusbite-api-1
```
```text
> docker compose exec -T cocina python -c "import urllib.request; urllib.request.urlopen('http://example.com', timeout=5); print('cocina salió a internet')"
Traceback (most recent call last):
  File "/usr/local/lib/python3.13/urllib/request.py", line 1331, in do_open
    h.request(req.get_method(), req.selector, req.data, headers,
    ~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
              encode_chunked=req.has_header('Transfer-encoding'))
              ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/http/client.py", line 1386, in request
    self._send_request(method, url, body, headers, encode_chunked)
    ~~~~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/http/client.py", line 1432, in _send_request
    self.endheaders(body, encode_chunked=encode_chunked)
    ~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/http/client.py", line 1381, in endheaders
    self._send_output(message_body, encode_chunked=encode_chunked)
    ~~~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/http/client.py", line 1141, in _send_output
    self.send(msg)
    ~~~~~~~~~^^^^^
  File "/usr/local/lib/python3.13/http/client.py", line 1085, in send
    self.connect()
    ~~~~~~~~~~~~^^
  File "/usr/local/lib/python3.13/http/client.py", line 1051, in connect
    self.sock = self._create_connection(
                ~~~~~~~~~~~~~~~~~~~~~~~^
        (self.host,self.port), self.timeout, self.source_address)
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/socket.py", line 844, in create_connection
    for res in getaddrinfo(host, port, 0, SOCK_STREAM):
               ~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/socket.py", line 983, in getaddrinfo
    for res in _socket.getaddrinfo(host, port, family, type, proto, flags):
               ~~~~~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
socket.gaierror: [Errno -3] Temporary failure in name resolution
System.Management.Automation.RemoteException
During handling of the above exception, another exception occurred:
System.Management.Automation.RemoteException
Traceback (most recent call last):
  File "<string>", line 1, in <module>
    import urllib.request; urllib.request.urlopen('http://example.com', timeout=5); print('cocina salió a internet')
                           ~~~~~~~~~~~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/urllib/request.py", line 189, in urlopen
    return opener.open(url, data, timeout)
           ~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/urllib/request.py", line 489, in open
    response = self._open(req, data)
  File "/usr/local/lib/python3.13/urllib/request.py", line 506, in _open
    result = self._call_chain(self.handle_open, protocol, protocol +
                              '_open', req)
  File "/usr/local/lib/python3.13/urllib/request.py", line 466, in _call_chain
    result = func(*args)
  File "/usr/local/lib/python3.13/urllib/request.py", line 1360, in http_open
    return self.do_open(http.client.HTTPConnection, req)
           ~~~~~~~~~~~~^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  File "/usr/local/lib/python3.13/urllib/request.py", line 1334, in do_open
    raise URLError(err)
urllib.error.URLError: <urlopen error [Errno -3] Temporary failure in name resolution>
```
