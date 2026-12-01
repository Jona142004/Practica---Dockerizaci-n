# ADR · Qué servicios escalan tal como están y cuáles no

## Contexto

La consigna pide al menos dos réplicas de la API detrás de un proxy, y que el
equipo decida qué servicios se pueden escalar tal como están y cuáles no, según
su mecanismo de comunicación. Cada servicio guarda algo distinto en memoria:

| Servicio | Mecanismo | Lo que guarda en memoria |
| --- | --- | --- |
| `api` | REST (HTTP) y WebSocket | Las conexiones WebSocket abiertas de sus páginas (los pedidos ya no: están en la base) |
| `cocina` | Sockets TCP: un mensaje JSON por conexión, terminado en salto de línea | Pedidos ya preparados, caja y facturas, por ID de pedido: si un pedido llega dos veces, devuelve el cobro y la factura que ya tenía |
| `db` | Protocolo de PostgreSQL | Es la base: guarda los pedidos en el volumen `datos-db` |
| `proxy` | HTTP y WebSocket | Nada del negocio |

El aviso de pedido listo lo envía la réplica que procesó el pedido, pero cada
página está conectada por WebSocket a una sola réplica, la que le asignó el
proxy.

## Decisión

- **API:** varias réplicas (`API_REPLICAS`, 2 por defecto). Con los pedidos en
  PostgreSQL, cualquier réplica puede atender cualquier petición.
- **Avisos WebSocket:** la réplica que deja un pedido `listo` publica un
  `NOTIFY` en el canal `pedidos_listos` de PostgreSQL. Cada réplica escucha ese
  canal (`LISTEN`) y reenvía el aviso a sus páginas (`app/almacen.py` y
  `app/main.py`).
- **cocina, db y proxy:** una sola instancia de cada uno.
- **nginx** vuelve a consultar el DNS de Docker cada 5 s (`resolve` y
  `resolver ... valid=5s` en `proxy/default.conf.template`) para repartir entre
  las réplicas que existan en cada momento, sin reiniciar el proxy (se probó en
  vivo: ver Evidencia).

## Alternativas

Comparamos las alternativas por si todos los clientes reciben los avisos, la
cantidad de componentes que requieren y qué pasa cuando se interrumpe el
servicio que los distribuye:

| Opción para los avisos | Alcance de los avisos | Componentes adicionales | Disponibilidad y límites |
| --- | --- | --- | --- |
| `LISTEN/NOTIFY` de PostgreSQL (elegida) | Todas las réplicas que escuchan el canal reciben el aviso. | Ninguno; PostgreSQL ya forma parte del sistema. | Depende de la base; los avisos durante una desconexión no quedan en cola. |
| Servicio de avisos aparte, con una réplica | Puede reenviar a todas las réplicas. | Añade un servicio. | Una réplica sería un punto único de falla. |
| Sesiones pegajosas en nginx (`ip_hash`) | No propaga avisos a clientes conectados a otras réplicas. | Ninguno. | Mantiene afinidad, pero no resuelve la difusión entre procesos. |
| Redis pub/sub | Los suscriptores conectados pueden recibir los avisos. | Añade Redis. | Depende de Redis y no conserva mensajes para suscriptores desconectados. |
| Dejarlo así y documentarlo | Cada página recibe solo avisos de su réplica. | Ninguno. | Mantiene la limitación actual. |

## Justificación

La API REST puede escalar porque los pedidos y las claves de idempotencia ya no
pertenecen a la memoria de una réplica: todas consultan PostgreSQL. Antes, la
evidencia 1 mostró consultas `404` y pedidos duplicados al usar memoria.

Las conexiones WebSocket sí permanecen en la memoria de cada réplica. Por eso,
con el mecanismo anterior, cada página recibió solo los avisos enviados por su
propia réplica (2 de 4). `ip_hash` podría mantener un cliente en una réplica,
pero no copiar a las demás los avisos que esa réplica genera. Con
`LISTEN/NOTIFY`, todas escuchan el canal de PostgreSQL y reenvían cada aviso a
las páginas conectadas localmente.

Cocina no se escala de la misma manera: su caja y sus facturas están en
memoria. Con dos réplicas, un reintento enviado a la otra cocina no encontraría
el registro del primer cobro y podría procesar y cobrar el pedido otra vez;
cada instancia también tendría su propia secuencia de facturas. PostgreSQL y
el proxy se mantienen como instancias únicas en esta práctica para centralizar
el almacén y conservar un único punto de entrada, sin implementar alta
disponibilidad para esos componentes.

## Relación con los escenarios de calidad

Con `LISTEN/NOTIFY`, las cuatro páginas de la evidencia 1 recibieron los cuatro
avisos aunque estuvieran conectadas a réplicas distintas. La clave única en
PostgreSQL también permitió que los reintentos distribuidos crearan un solo
pedido. En cambio, como cocina tiene una sola instancia, cuando se detuvo la
evidencia 4, parte C, la API aceptó los pedidos, pero estos terminaron en
`error_cocina`.

## Evidencia

- [Evidencia 1](evidencias/1-api-escalada.md), con 4 páginas abiertas y 4
  pedidos:
  - con los pedidos en memoria, cada página recibió **2 de 4** avisos: solo los
    de su réplica;
  - con PostgreSQL y LISTEN/NOTIFY, cada página recibió **4 de 4**.
- [Evidencia 4](evidencias/4-caidas.md):
  - parte A (`docker stop` sobre una réplica): los 14 `POST` respondieron
    `201`; 13 pedidos quedaron `listo` y 1 quedó en `en_cocina`. En la lista
    falta la factura `F-00006`;
  - parte B (`docker kill`): de 14 `POST`, 13 respondieron `201` y uno no
    recibió respuesta antes del límite de 15 s del script; 2 pedidos quedaron
    en `en_cocina` y faltan las facturas `F-00017` y `F-00019`;
  - parte E: un proceso que se cae solo se reinicia, pero una réplica detenida
    con `docker stop` o `docker kill` no se reinicia sola.
- Cambio de réplicas en vivo (30-11-2026), medido desde el navegador a través
  del proxy:
  - con `docker compose up -d --scale api=3`, Docker creó `api-3` y no reinició
    el proxy (quedó `Running`). De 12 peticiones a `/health`, cada réplica
    atendió 4 (cabecera `X-Replica`: `172.19.0.2`, `172.19.0.3` y la nueva
    `172.19.0.5`);
  - `/estadisticas` devolvió lo mismo en las 3 réplicas (49 pedidos listos,
    209.25), así que la réplica nueva también lee de la base;
  - con `docker compose up -d`, sin `--scale`, Docker eliminó `api-3`
    (`Removed`) y el proxy volvió a repartir entre las 2 réplicas configuradas.

## Consecuencias

El escalado en vivo a tres réplicas no requirió reiniciar nginx porque la
configuración usa `resolve` y vuelve a consultar el DNS de Docker cada cinco
segundos. Sin esa resolución dinámica, nginx podría conservar direcciones
anteriores y no detectar nuevas réplicas automáticamente. La alternativa de
configurar `API_REPLICAS=3` en `.env` no se probó en esa evidencia.

Cuando una réplica se detuvo o murió mientras procesaba solicitudes, las
demás siguieron atendiendo, pero algunos pedidos quedaron en `en_cocina` y no
aparecieron sus facturas. No se confirmó la causa ni si cocina alcanzó a
cobrar esos pedidos; los registros de esa ejecución no se conservaron. Incluso
con `docker stop`, que permite un apagado ordenado, se observó un pedido en ese
estado. Haría falta investigar y, para una recuperación fiable, incorporar
procesamiento persistente, reintentos controlados e idempotencia en cocina.

La política `restart: unless-stopped` sí recuperó un proceso que terminó por
una caída, pero no reinició automáticamente los contenedores detenidos de
forma manual con `docker stop` o `docker kill`. Además, si se interrumpe la
escucha de PostgreSQL, los avisos publicados durante la desconexión se pierden;
la página puede consultar el estado actualizado al pulsar **Actualizar** o
recargar.

Cada réplica de la API tiene un pool PostgreSQL de hasta 10 conexiones y abre
además una conexión para escuchar avisos. PostgreSQL permite 100 conexiones
simultáneas por defecto, pero ese total también debe cubrir las conexiones
administrativas y de otros clientes; por ello, diez réplicas con el pool al
máximo no serían un límite operativo seguro.

## Estado

Aceptada. Implementada en `docker-compose.yml` (`deploy.replicas`),
`proxy/default.conf.template`, `app/almacen.py` y `app/main.py`.
