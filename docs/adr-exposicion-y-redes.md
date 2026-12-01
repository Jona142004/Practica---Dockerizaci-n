# ADR · Qué servicios se exponen y cómo se organizan las redes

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

Comparamos las alternativas por la exposición desde fuera, los privilegios de
los procesos y la complejidad operativa:

| Opción | Seguridad y exposición | Procesos sin root | Complejidad |
| --- | --- | --- | --- |
| Proxy como única entrada y dos redes (elegida) | Sí; solo el proxy publica un puerto y la red interna aísla los servicios. | Sí, nginx, API y cocina usan usuarios sin privilegios. | Requiere configurar el proxy y dos redes. |
| Publicar la API directamente | Expone la API y elimina el aislamiento que aporta el proxy. | Sí, si se configura así. | Menor; no requiere proxy. |
| Una sola red para todos | Los servicios internos quedan alcanzables desde más contenedores. | Sí, si se configura así. | Menor, pero con menos aislamiento. |
| Traefik con el socket de Docker | El acceso al socket puede permitir controlar Docker y los recursos del host. | No queda garantizado por esta alternativa. | Añade configuración de Traefik y del socket. |
| nginx oficial con proceso principal como root | Aumenta el impacto potencial de un proceso comprometido. | No, el proceso principal corre como root. | Sencilla de desplegar. |

## Justificación

Las dos redes limitan quién puede comunicarse con cada servicio: el proxy está
solo en `frontal`, mientras que cocina y PostgreSQL están en `interna`. La API
pertenece a ambas porque recibe tráfico del proxy y, a su vez, necesita acceder
a cocina y a la base. Con `internal: true`, la red interna queda aislada del
acceso externo; la evidencia 3 también confirmó que cocina no pudo resolver un
dominio de Internet.

No publicar el puerto de PostgreSQL evita habilitar una ruta de acceso externa
innecesaria. Para tareas administrativas se puede usar
`docker compose exec db psql -U campusbite -d campusbite`. Ejecutar los
servicios como usuarios sin root limita los privilegios disponibles dentro de
cada contenedor. Los *healthchecks* y las condiciones de `depends_on` evitan
iniciar los servicios dependientes antes de que sus requisitos estén listos.

## Relación con los escenarios de calidad

En el escenario de fallo de cocina, la API siguió aceptando los diez pedidos
(`201`) y los registró con `error_cocina`, por lo que la caída del servicio no
detuvo la API. Como escenario adicional de seguridad, si alguien desde fuera
intenta conectarse directamente a PostgreSQL, se espera que no pueda hacerlo
porque el puerto 5432 no está publicado. La medida verificable es que no haya
conexiones externas exitosas a ese puerto y que el acceso sea posible solo
desde los servicios autorizados en la red interna.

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

El proxy es el único punto de entrada y, por eso, también un punto único de
falla: si se detiene, los clientes no pueden acceder aunque la API siga activa.
La base tampoco está disponible directamente desde fuera; su administración
requiere ejecutar un cliente dentro del contenedor o de la red correspondiente.

`restart: unless-stopped` permite recuperar procesos que terminan por una
caída, pero no revierte una parada manual con `docker stop` o `docker kill`.
La evidencia 4, parte E, mostró que Docker reinició una réplica cuando murió su
proceso; en las partes A y B las paradas manuales no se reiniciaron solas. En
la parte B, una petición excedió el límite de espera de 15 segundos del script.
nginx no tiene configurado aquí un `proxy_connect_timeout` explícito; conviene
evaluar un límite menor para acotar la espera, verificando que no afecte
conexiones lentas legítimas.

Al detener cocina, las primeras solicitudes informaron que la conexión se
cerró; después, el DNS interno dejó de resolver el nombre `cocina` y las
siguientes fallaron con `gaierror`. La configuración de puerto y réplicas por
variables de entorno permite adaptar el despliegue sin modificar el código.

## Estado

Aceptada. Implementada en `docker-compose.yml`, `proxy/` y en los Dockerfiles
de la API y cocina.
