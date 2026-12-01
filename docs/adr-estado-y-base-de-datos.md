# ADR · Dónde vive el estado y qué base de datos usamos

## Contexto

En la práctica anterior, los pedidos y las claves de idempotencia vivían en
diccionarios dentro del proceso de la API (`pedidos` y `claves_idempotencia`
en `app/pedidos.py`). Con un solo proceso funcionaba, pero los pedidos se
perdían al detener o reiniciar la API.

En esta práctica la API corre con **dos réplicas** (o más, con `API_REPLICAS`)
detrás de un proxy, y la
consigna pide que los pedidos se guarden en una base de datos que corra en su
propio contenedor y que sobrevivan a que el sistema se detenga, se elimine y se
vuelva a levantar. Con el estado en memoria, cada réplica tendría sus propios
pedidos: un pedido creado en una réplica no existiría en la otra.

Hoy el sistema guarda estado en cuatro lugares:

| Estado | Dónde vive | Código |
| --- | --- | --- |
| Pedidos y claves de idempotencia | Tabla `pedidos` de PostgreSQL, en el volumen `datos-db` | `app/almacen.py` |
| Pedidos ya preparados, caja y facturas | Memoria del contenedor `cocina` | `cocina/servidor.py`, `cocina/registros.py` |
| Conexiones WebSocket abiertas | Memoria de cada réplica de la API | `app/avisos.py` |
| Contraseña de la base | Volumen `secretos`, creado por el contenedor `secretos` | `docker-compose.yml` |

## Decisión

Guardar los pedidos y las claves de idempotencia en **PostgreSQL 18**
(`postgres:18.7-alpine3.24`), en su propio contenedor `db`, con los datos en el
volumen `datos-db`. La tabla `pedidos` guarda la clave de idempotencia en una
columna `UNIQUE`, y cada pedido nuevo se inserta con
`INSERT ... ON CONFLICT (clave_idempotencia) DO NOTHING` (`app/almacen.py`).

La variable `ALMACEN` elige dónde guarda la API: `postgres`, que es lo que usa
Docker, o `memoria`, que se conserva para las pruebas automáticas y para la
evidencia 1. Lo que guarda cocina (pedidos ya preparados, caja y facturas) no
se cambió: sigue en la memoria de su contenedor.

## Alternativas

Comparamos las alternativas por persistencia, consistencia e idempotencia al
compartir datos entre réplicas, y por el mecanismo necesario para distribuir
avisos:

| Opción | Persistencia | Consistencia e idempotencia | Avisos entre réplicas |
| --- | --- | --- | --- |
| PostgreSQL (elegida) | Sí, con los datos en un volumen. | Sí, mediante restricciones únicas y operaciones compartidas. | Sí, con `LISTEN/NOTIFY`. |
| MySQL / MariaDB | Sí. | Sí, con claves únicas y transacciones. | Requiere otro mecanismo de publicación. |
| MongoDB | Sí. | Sí, con índices únicos y operaciones atómicas. | Puede usar Change Streams, con configuración adicional. |
| Seguir en memoria | No; se pierde al reiniciar. | No; cada réplica mantiene datos distintos. | No; los avisos se limitan a cada proceso. |

## Justificación

Con los pedidos en memoria, las réplicas no compartían sus diccionarios: en la
evidencia 1, 8 de 16 consultas devolvieron `404` y cuatro envíos con la misma
clave produjeron dos pedidos. PostgreSQL resuelve ese problema al ser el almacén
compartido. La restricción `UNIQUE` sobre `clave_idempotencia`, junto con
`INSERT ... ON CONFLICT DO NOTHING`, hace que una sola inserción cree el pedido;
las demás solicitudes recuperan el registro existente y verifican que los datos
coincidan.

SQLite puede persistir en un volumen, pero no cumple tan bien el requisito de
tener una base de datos servidor en su propio contenedor para el uso concurrente
de varias réplicas. PostgreSQL también ofrece `LISTEN/NOTIFY`, que permite
distribuir los avisos de pedidos listos sin agregar otro servicio.

## Relación con los escenarios de calidad

Los escenarios de reintentos sin duplicación y consulta del estado ahora se
ejecutan con dos réplicas de Uvicorn detrás de nginx, ambas conectadas a
PostgreSQL y compartiendo pedidos y claves. En la evidencia 1, los cuatro
envíos con la misma clave devolvieron un solo pedido y las 16 consultas de
estado respondieron `200`. Antes, con datos en memoria, una consulta podía
llegar a una réplica que no tenía el pedido y devolver `404`.

## Evidencia

- [Evidencia 1](evidencias/1-api-escalada.md), con 2 réplicas:
  - **Pedidos en memoria:** de 16 consultas `GET /pedidos/{id}`, 8 respondieron
    `404`, porque cada pedido solo existía en la réplica que lo creó. Cuatro
    envíos con la misma `Idempotency-Key` crearon **2 pedidos distintos**.
  - **Pedidos en PostgreSQL:** las 16 consultas respondieron `200`, y los cuatro
    envíos con la misma clave devolvieron **un solo pedido**.
- [Evidencia 2](evidencias/2-persistencia.md): 3 pedidos listos (facturas
  `F-00022` a `F-00024`) siguieron iguales después de `docker compose down` y
  `docker compose up`. Los volúmenes `campusbite_datos-db` y
  `campusbite_secretos` no se borraron, y las estadísticas no cambiaron (14
  pedidos listos, 50.25). El pedido nuevo creado después del reinicio recibió la
  factura `F-00001`, y la base quedó con dos pedidos con esa misma factura.
- [Evidencia 4](evidencias/4-caidas.md), parte D: con la base detenida, las
  peticiones 4, 5 y 6 respondieron `503` a los 5 s (5005–5006 ms), y los 3
  pedidos que sí se crearon (`201`) quedaron en `en_cocina`. Cuando la base
  volvió, un pedido nuevo se creó (`201`) sin reiniciar la API.

## Consecuencias

Los pedidos persisten al ejecutar `docker compose down` y volver a levantar el
sistema, porque los datos están en un volumen; `docker compose down -v` también
borra ese volumen y, por tanto, los pedidos y la contraseña almacenada. Esta
persistencia no incluye la caja ni la numeración de cocina: como siguen en la
memoria del contenedor, al reiniciarlo la numeración vuelve a `F-00001`, que
puede repetirse en la base. Para evitarlo habría que guardar la numeración en
PostgreSQL y asignar facturas mediante una secuencia compartida.

La API depende ahora de PostgreSQL: si la base no está disponible, algunas
peticiones responden `503` tras esperar hasta 5 segundos. La evidencia 4, parte
D, muestra que la API vuelve a crear pedidos cuando la base regresa, sin
reiniciar las réplicas. También se observaron pedidos que quedaron en
`en_cocina` durante fallos de la base o de una réplica; esos casos requieren
recuperación del procesamiento además de persistir el pedido.

## Estado

Aceptada. Implementada en `app/almacen.py` y en los servicios `db` y `secretos`
de `docker-compose.yml`.
