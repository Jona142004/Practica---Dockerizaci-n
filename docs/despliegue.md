# Diagrama de despliegue

CampusBite se levanta con `docker compose up -d --build` a partir de
`docker-compose.yml`. Este diagrama muestra los contenedores, las redes, los
volúmenes y el único puerto publicado. GitHub dibuja el diagrama Mermaid; si tu
visor no lo muestra, está también como imagen en [img/despliegue.png](img/despliegue.png).

```mermaid
flowchart LR
    cliente(["Navegador o cliente HTTP"])

    subgraph docker["Docker · proyecto campusbite"]
        direction LR

        subgraph frontal["Red frontal"]
            proxy["proxy<br/>nginx sin root · :8080"]
        end

        subgraph replicas["api × API_REPLICAS (2 por defecto) · redes frontal e interna"]
            api1["api-1<br/>FastAPI · :8000"]
            api2["api-2<br/>FastAPI · :8000"]
        end

        subgraph interna["Red interna · internal: true"]
            cocina["cocina<br/>servidor TCP · :9000"]
            db[("db<br/>PostgreSQL 18 · :5432")]
        end

        secretos["secretos<br/>busybox · se ejecuta una vez y termina"]
        vdatos[("volumen datos-db")]
        vsecretos[("volumen secretos")]
    end

    cliente -- "HTTP y WebSocket · localhost:8080<br/>único puerto publicado (PUERTO)" --> proxy
    proxy -- "HTTP y WebSocket" --> api1
    proxy -- "HTTP y WebSocket" --> api2
    api1 -- "TCP, un JSON por línea" --> cocina
    api2 -- "TCP, un JSON por línea" --> cocina
    api1 -- "SQL y LISTEN/NOTIFY" --> db
    api2 -- "SQL y LISTEN/NOTIFY" --> db
    db --- vdatos
    secretos -- "crea la contraseña" --> vsecretos
    vsecretos -. "solo lectura" .-> db
    vsecretos -. "solo lectura" .-> api1
    vsecretos -. "solo lectura" .-> api2
```

## Contenedores

| Contenedor | Imagen | Usuario | Redes | Puerto interno | Publicado | Volúmenes | Se considera listo cuando | Reinicio |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `secretos` | `busybox:1.38.0` | root (termina enseguida) | ninguna (`network_mode: none`) | — | no | `secretos:/secretos` | Termina con código 0 | no |
| `db` | `postgres:18.7-alpine3.24` | postgres | interna | 5432 | no | `datos-db:/var/lib/postgresql`, `secretos:/run/secretos:ro` | `pg_isready` responde por TCP | `unless-stopped` |
| `cocina` | `campusbite/cocina:local` (`cocina.Dockerfile`) | cocina (uid 10002) | interna | 9000 (`COCINA_PUERTO`) | no | — | Responde un resumen por TCP (`python -m cocina.salud`) | `unless-stopped` |
| `api` × 2 | `campusbite/api:local` (`api.Dockerfile`) | campusbite (uid 10001) | frontal, interna | 8000 (`API_PUERTO`) | no | `secretos:/run/secretos:ro` | `GET /health` responde 200 (`python -m app.salud`) | `unless-stopped` |
| `proxy` | `campusbite/proxy:local` (`proxy/Dockerfile`, base `nginx/nginx-unprivileged:1.30.8-alpine3.24-slim`) | nginx (uid 101) | frontal | 8080 | **sí: `PUERTO` → 8080** | — | `GET /health` por el propio proxy | `unless-stopped` |

## Redes

| Red | Contenedores | Para qué |
| --- | --- | --- |
| `frontal` | proxy, api | El proxy reparte las peticiones entre las réplicas. |
| `interna` (`internal: true`) | api, cocina, db | La API habla con cocina y con la base. Docker no la conecta con el exterior: no entra ni sale tráfico fuera de Docker. |

La API es el único servicio que está en las dos redes. El proxy no ve a `db`
ni a `cocina`, y `db` y `cocina` no ven al proxy.

## Volúmenes

| Volumen | Dónde se monta | Qué guarda | Se borra con |
| --- | --- | --- | --- |
| `datos-db` | `db:/var/lib/postgresql` | La base de datos con los pedidos | `docker compose down -v` |
| `secretos` | `secretos:/secretos`, `db` y `api` en `/run/secretos` (solo lectura) | La contraseña de PostgreSQL | `docker compose down -v` |

## Orden de arranque

`depends_on` con condiciones hace que nadie empiece antes que sus dependencias:

1. `secretos` crea la contraseña y termina (`service_completed_successfully`).
2. `db` arranca y `cocina` arranca. Cada una pasa a `healthy` con su chequeo.
3. Las réplicas de `api` arrancan cuando `db` y `cocina` están `healthy`, crean
   la tabla si no existe y pasan a `healthy`.
4. `proxy` arranca cuando las réplicas de `api` están `healthy`.
