# Evidencia 2: los pedidos sobreviven a docker compose down y up

Generado con `scripts\evidencia-2-persistencia.ps1` el 2026-11-30 13:57:38.
Equipo: MSI · Docker Engine 29.5.3 · proxy en http://localhost:8080


## Sistema encendido con PostgreSQL

```text
> docker compose up -d
 Container campusbite-db-1 Running 
 Container campusbite-cocina-1 Running 
 Container campusbite-api-1 Running 
 Container campusbite-api-2 Running 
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
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Healthy 
 Container campusbite-api-1 Healthy
```
Se crean 3 pedidos y se espera a que cocina los prepare.

| Pedido | Cliente | Estado | Factura |
| --- | --- | --- | --- |
| 2a1b376b-15dc-41cd-8ad1-6ce3ed30c131 | Persistencia 1 | listo | F-00022 |
| 89b7f7f3-5462-40b8-99bd-8111f1d77191 | Persistencia 2 | listo | F-00024 |
| ae244388-4cee-4eef-a6ae-039806122086 | Persistencia 3 | listo | F-00023 |

Estadísticas antes de bajar: {"pedidos_listos":14,"importe_total":"50.25"}

## Bajar el sistema: se eliminan contenedores y redes

```text
> docker compose down
 Container campusbite-proxy-1 Stopping 
 Container campusbite-proxy-1 Stopped 
 Container campusbite-proxy-1 Removing 
 Container campusbite-proxy-1 Removed 
 Container campusbite-api-1 Stopping 
 Container campusbite-api-2 Stopping 
 Container campusbite-api-1 Stopped 
 Container campusbite-api-1 Removing 
 Container campusbite-api-1 Removed 
 Container campusbite-api-2 Stopped 
 Container campusbite-api-2 Removing 
 Container campusbite-api-2 Removed 
 Container campusbite-db-1 Stopping 
 Container campusbite-cocina-1 Stopping 
 Container campusbite-cocina-1 Stopped 
 Container campusbite-cocina-1 Removing 
 Container campusbite-cocina-1 Removed 
 Container campusbite-db-1 Stopped 
 Container campusbite-db-1 Removing 
 Container campusbite-db-1 Removed 
 Container campusbite-secretos-1 Stopping 
 Container campusbite-secretos-1 Stopped 
 Container campusbite-secretos-1 Removing 
 Container campusbite-secretos-1 Removed 
 Network campusbite_interna Removing 
 Network campusbite_frontal Removing 
 Network campusbite_frontal Removed 
 Network campusbite_interna Removed
```
```text
> docker compose ps -a
NAME      IMAGE     COMMAND   SERVICE   CREATED   STATUS    PORTS
```

Los volúmenes no se borran con `down` (solo con `down -v`):

```text
> docker volume ls --filter label=com.docker.compose.project=campusbite
DRIVER    VOLUME NAME
local     campusbite_datos-db
local     campusbite_secretos
```

## Volver a levantar

En la salida se ve el orden de arranque: cada servicio espera a que sus dependencias estén sanas (Waiting / Healthy).

```text
> docker compose up -d
 Network campusbite_frontal Creating 
 Network campusbite_frontal Created 
 Network campusbite_interna Creating 
 Network campusbite_interna Created 
 Container campusbite-secretos-1 Creating 
 Container campusbite-cocina-1 Creating 
 Container campusbite-cocina-1 Created 
 Container campusbite-secretos-1 Created 
 Container campusbite-db-1 Creating 
 Container campusbite-db-1 Created 
 Container campusbite-api-2 Creating 
 Container campusbite-api-1 Creating 
 Container campusbite-api-2 Created 
 Container campusbite-api-1 Created 
 Container campusbite-proxy-1 Creating 
 Container campusbite-proxy-1 Created 
 Container campusbite-secretos-1 Starting 
 Container campusbite-cocina-1 Starting 
 Container campusbite-secretos-1 Started 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-cocina-1 Started 
 Container campusbite-secretos-1 Exited 
 Container campusbite-db-1 Starting 
 Container campusbite-db-1 Started 
 Container campusbite-secretos-1 Waiting 
 Container campusbite-db-1 Waiting 
 Container campusbite-cocina-1 Waiting 
 Container campusbite-secretos-1 Exited 
 Container campusbite-cocina-1 Healthy 
 Container campusbite-db-1 Healthy 
 Container campusbite-api-1 Starting 
 Container campusbite-api-1 Started 
 Container campusbite-api-2 Starting 
 Container campusbite-api-2 Started 
 Container campusbite-api-1 Waiting 
 Container campusbite-api-2 Waiting 
 Container campusbite-api-1 Healthy 
 Container campusbite-api-2 Healthy 
 Container campusbite-proxy-1 Starting 
 Container campusbite-proxy-1 Started
```

## Los mismos pedidos, consultados después de levantar

| Pedido | Respuesta | Réplica | Estado | Factura | Igual que antes |
| --- | --- | --- | --- | --- | --- |
| 2a1b376b-15dc-41cd-8ad1-6ce3ed30c131 | 200 | campusbite-api-2 | listo | F-00022 | True |
| 89b7f7f3-5462-40b8-99bd-8111f1d77191 | 200 | campusbite-api-1 | listo | F-00024 | True |
| ae244388-4cee-4eef-a6ae-039806122086 | 200 | campusbite-api-2 | listo | F-00023 | True |

Estadísticas después de levantar: {"pedidos_listos":14,"importe_total":"50.25"}

## Un pedido nuevo después del reinicio

Cocina también se reinició. Su caja y su numeración de facturas viven en memoria (no en la base de datos).

Pedido 94199df1-ab86-4c08-928c-7529d846a692: estado listo, factura F-00001

Números de factura que aparecen en más de un pedido de la base:

```text
> psql: SELECT factura, count(*) AS pedidos, min(creado_en) AS primero, max(creado_en) AS ultimo FROM pedidos WHERE factura IS NOT NULL GROUP BY factura HAVING count(*) > 1 ORDER BY factura
 factura | pedidos |            primero            |            ultimo             
---------+---------+-------------------------------+-------------------------------
 F-00001 |       2 | 2026-11-30 15:17:25.659921+00 | 2026-11-30 18:58:13.265168+00
(1 row)
```
