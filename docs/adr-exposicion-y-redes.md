# ADR · Qué servicios se exponen y cómo se organizan las redes

<!--
Contexto, Decisión, Evidencia y Estado los redactó la IA con los hechos del
sistema y de las evidencias. Alternativas, Justificación, Relación con los
escenarios de calidad y Consecuencias las escriben ustedes, con las preguntas
guía de cada sección. Revisen todo y borren estos comentarios antes de entregar.
-->

## Contexto

En la práctica anterior, la API y cocina se arrancaban a mano, cada una con su
propio comando, y escuchaban en puertos de la máquina: la API en
`127.0.0.1:8000` y cocina en `127.0.0.1:9000`. Cualquier programa de la misma
máquina podía conectarse directo a cocina, sin pasar por la API.

La consigna pide que un proxy sea el **único punto de entrada**, que la base de
datos y los servicios internos no sean accesibles desde fuera, que ningún
servicio empiece a atender antes de que sus dependencias estén listas y que un
contenedor que se cae se recupere sin intervención.

Los caminos de comunicación del sistema son: navegador → proxy → API, y API →
cocina y base de datos.

## Decisión

- **Un solo puerto publicado:** el del proxy, `PUERTO` (8080 por defecto), que
  llega al 8080 del contenedor.
- **Dos redes:** `frontal`, con el proxy y la API, e `interna`
  (`internal: true`), con la API, cocina y la base. La API es el único servicio
  que está en las dos. El contenedor `secretos` no tiene red
  (`network_mode: none`).
- **Procesos sin root:** nginx con la imagen
  `nginx/nginx-unprivileged:1.30.8-alpine3.24-slim` (usuario 101), la API con el
  usuario 10001 y cocina con el 10002.
- **Orden de arranque:** cada servicio que queda corriendo tiene un
  *healthcheck*, y `depends_on` lo hace esperar: `db` arranca cuando `secretos`
  terminó; la API, cuando `secretos` terminó y `db` y `cocina` están sanos; el
  proxy, cuando la API está sana.
- **Reinicio automático:** `restart: unless-stopped` en los servicios que quedan
  corriendo.

## Alternativas

<!-- Opciones que se consideraron. Completen con sus criterios. -->

| Opción | | | |
| --- | --- | --- | --- |
| Proxy como única entrada, dos redes (elegida) | | | |
| Publicar la API directamente, sin proxy | | | |
| Una sola red para todos | | | |
| Traefik con el socket de Docker | | | |
| nginx oficial (proceso principal como root) | | | |

## Justificación

<!-- Preguntas guía:
- ¿Qué gana el sistema con dos redes en vez de una?
- ¿Por qué la API tiene que estar en las dos?
- ¿Qué significa internal: true y qué efecto tuvo? (cocina no sale a internet)
- ¿Por qué no publicar el puerto de la base, aunque sea para depurar?
  (alternativa: docker compose exec db psql)
-->

## Relación con los escenarios de calidad

<!-- - Fallo del servicio de cocina: cocina queda aislada en la red interna y,
  si se cae, la API sigue respondiendo (evidencia 4, C).
- Pueden proponer un escenario nuevo de seguridad: "una persona en la red intenta
  conectarse a la base" -> respuesta esperada y medida. -->

## Evidencia

- [Evidencia 3](evidencias/3-red-interna.md):
  - `docker compose ps` muestra un solo puerto publicado:
    `0.0.0.0:8080->8080`, en el proxy.
  - Desde la máquina, solo `localhost:8080` acepta conexiones; los puertos
    8000, 9000 y 5432 no.
  - Desde el contenedor del proxy, `db` y `cocina` no existen
    (`bad address`), pero la API sí responde.
  - Desde una réplica de la API, `db:5432` y `cocina:9000` sí conectan.
  - La red `interna` tiene `Internal=true`, y desde cocina no se puede salir a
    internet (`Temporary failure in name resolution`).
- [Evidencia 2](evidencias/2-persistencia.md): al levantar, la salida de
  `docker compose up` muestra cómo cada servicio espera (`Waiting`) a que sus
  dependencias estén `Healthy`.
- [Evidencia 4](evidencias/4-caidas.md):
  - parte C: con cocina detenida, la API siguió respondiendo `201` a los 10
    pedidos, y todos terminaron en `error_cocina`;
  - parte E: al matar el proceso de una réplica desde dentro del contenedor,
    Docker la reinició sola (reinicios: 0 → 1) y volvió a `healthy`;
  - parte B: después de un `docker kill` sobre una réplica, una petición no
    recibió respuesta antes del límite de 15 s del script.

## Consecuencias

<!-- Hechos observados que conviene explicar:
- Para entrar a la base hay que usar docker compose exec, no un cliente externo.
- El proxy es un punto único de falla.
- Al matar una réplica con docker kill, una petición no recibió respuesta antes
  del límite de 15 s del script (evidencia 4, B). Pista para investigar: por defecto nginx espera hasta 60 s
  para conectar con una réplica (proxy_connect_timeout). ¿Lo cambiarían?
- Cuando cocina se detuvo, el error pasó de "cerró la conexión" a "gaierror":
  el nombre cocina desaparece del DNS de Docker (evidencia 4, C).
-->

## Estado

Aceptada. Implementada en `docker-compose.yml`, `proxy/` y en los Dockerfiles
de la API y cocina.
