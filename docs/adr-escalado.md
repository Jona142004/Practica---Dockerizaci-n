# ADR · Qué servicios escalan tal como están y cuáles no

<!--
Contexto, Decisión, Evidencia y Estado los redactó la IA con los hechos del
sistema y de las evidencias. Alternativas, Justificación, Relación con los
escenarios de calidad y Consecuencias las escriben ustedes, con las preguntas
guía de cada sección. Revisen todo y borren estos comentarios antes de entregar.
-->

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

<!-- Para los avisos con varias réplicas se consideraron estas opciones.
Completen con sus criterios. -->

| Opción para los avisos | | | |
| --- | --- | --- | --- |
| LISTEN/NOTIFY de PostgreSQL (elegida) | | | |
| Servicio de avisos aparte, con 1 réplica | | | |
| Sesiones pegajosas en nginx (ip_hash) | | | |
| Redis pub/sub | | | |
| Dejarlo así y documentarlo | | | |

## Justificación

<!-- Preguntas guía, servicio por servicio:
- REST: ¿por qué escala ahora y antes no? (evidencia 1: 404 e IDs duplicados en memoria)
- WebSocket: ¿por qué en memoria cada página recibía solo 2 de 4 avisos?
  ¿Por qué ip_hash no lo resuelve del todo?
- TCP de cocina: ¿qué pasaría con 2 réplicas de cocina si un pedido se reintenta
  y cae en la otra? ¿y con la numeración de facturas?
- Base y proxy: ¿por qué una sola instancia en esta práctica?
-->

## Relación con los escenarios de calidad

<!-- - Cliente WebSocket desconectado: los demás clientes siguen recibiendo avisos,
  ahora aunque estén en otra réplica (evidencia 1).
- Reintentos sin duplicación: un solo pedido aunque los reintentos caigan en
  réplicas distintas (evidencia 1).
- Fallo del servicio de cocina: al ser una sola instancia, si cae, los pedidos
  quedan en error_cocina (evidencia 4, C). -->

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

<!-- Hechos observados que conviene explicar:
- Escalar en vivo: con --scale api=3, nginx repartió entre las 3 réplicas sin
  reiniciarse (ver Evidencia). ¿Por qué no hizo falta reiniciar el proxy?
  (resolve + resolver valid=5s). ¿Qué pasaría sin resolve? La otra forma,
  API_REPLICAS=3 en .env y docker compose up -d, no se probó.
- Si una réplica se detiene o muere, las demás siguen atendiendo, pero los
  pedidos que esa réplica estaba procesando quedaron en en_cocina, y faltan sus
  facturas en la lista: cocina probablemente sí los cobró (evidencia 4, A y B).
  Ojo: en la parte A el apagado fue ordenado (docker stop) y aun así quedó un
  pedido en en_cocina. La causa no está confirmada: los logs de esa corrida se
  perdieron al recrear los contenedores.
- Un proceso que se cae solo se reinicia (restart: unless-stopped), pero una
  parada con docker stop o docker kill no (evidencia 4, B y E).
- El aviso puede perderse si la escucha de PostgreSQL se corta (por ejemplo, al
  reiniciar la base); la página lo recupera con Actualizar.
-->

## Estado

Aceptada. Implementada en `docker-compose.yml` (`deploy.replicas`),
`proxy/default.conf.template`, `app/almacen.py` y `app/main.py`.
