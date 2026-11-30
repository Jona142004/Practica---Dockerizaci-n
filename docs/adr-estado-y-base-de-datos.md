# ADR · Dónde vive el estado y qué base de datos usamos

<!--
Contexto, Decisión, Evidencia y Estado los redactó la IA con los hechos del
sistema y de las evidencias. Alternativas, Justificación, Relación con los
escenarios de calidad y Consecuencias las escriben ustedes, con las preguntas
guía de cada sección. Revisen todo y borren estos comentarios antes de entregar.
-->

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

<!-- Opciones que se consideraron. Elijan sus criterios (por ejemplo:
consistencia con 2 réplicas, idempotencia, cómo se comprueba que está lista,
cuánto cambia el código) y completen la tabla. -->

| Opción | | | |
| --- | --- | --- | --- |
| PostgreSQL (elegida) | | | |
| MySQL / MariaDB | | | |
| MongoDB | | | |
| Seguir en memoria | | | |

## Justificación

<!-- Preguntas guía:
- ¿Qué garantiza la restricción UNIQUE cuando el mismo pedido llega a dos
  réplicas a la vez? (app/almacen.py, INSERT ... ON CONFLICT DO NOTHING)
- ¿Por qué no basta SQLite en un volumen? (la consigna pide la base en su
  propio contenedor)
- ¿Qué más aportó PostgreSQL? (LISTEN/NOTIFY para los avisos: ver el ADR de escalado)
-->

## Relación con los escenarios de calidad

<!-- Escenarios de docs/escenarios-calidad.md:
- Reintentos sin duplicación: ahora se cumple aunque los reintentos caigan en
  réplicas distintas (evidencia 1).
- Consulta del estado del pedido: cualquier réplica responde 200 (evidencia 1).
¿Cambia el entorno o la medida de algún escenario ahora que hay réplicas y base? -->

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

<!-- Hechos observados que conviene explicar:
- Los pedidos sobreviven a docker compose down y up; solo down -v los borra
  (evidencia 2).
- La numeración de facturas de cocina se reinicia: F-00001 quedó repetida en la
  base (evidencia 2). ¿Por qué pasa? ¿Cómo lo evitarían?
- Sin base, la API responde 503 a los 5 s y se recupera sola cuando la base
  vuelve (evidencia 4, D).
- Los pedidos a medio procesar cuando cayó la base o una réplica quedaron en
  en_cocina (evidencia 4: A, B y D).
-->

## Estado

Aceptada. Implementada en `app/almacen.py` y en los servicios `db` y `secretos`
de `docker-compose.yml`.
