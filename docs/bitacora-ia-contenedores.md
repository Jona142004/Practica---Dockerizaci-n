# Bitácora de IA · CampusBite en contenedores

Herramienta: Claude (modelo Claude Opus 5.5) en claude.ai, con acceso a la
laptop de Jonnathan (carpeta Descargas y vista de la pantalla).

<!--
REGISTRO PREPARADO POR LA IA con lo que ella misma hizo en esta sesión, para que
lo revisen. Completen la columna "Qué hicimos con eso" y agreguen sus propias
consultas (por ejemplo, las que hicieron en VS Code). La bitácora tiene que
contar la verdad: si algo lo escribió la IA, que diga que lo escribió la IA.
-->

| # | Consulta | Qué respondió o hizo la IA | Qué hicimos con eso | ¿Se equivocó o no aplicaba? |
| --- | --- | --- | --- | --- |
| 1 | Hacer la práctica usando la laptop | Propuso 4 decisiones con 3 opciones cada una y una recomendada: base de datos, avisos con varias réplicas, proxy y manejo de la contraseña. | | |
| 2 | Guardar los pedidos en una base de datos | Escribió `app/almacen.py` (almacén en memoria y en PostgreSQL) y adaptó `pedidos.py`, `estadisticas.py`, `cliente_cocina.py`, `main.py` y las pruebas. Lo probó fuera de Docker con PostgreSQL y 2 réplicas; pasaron las 28 pruebas. | | En su base de pruebas el texto volvía como bytes (codificación SQL_ASCII); agregó `client_encoding=utf8`. Con la base caída la API esperaba 30 s; lo bajó a 5 s con respuesta 503. |
| 3 | Dockerfiles, compose y proxy | Escribió `api.Dockerfile`, `cocina.Dockerfile`, `.dockerignore`, `docker-compose.yml`, `proxy/`, `.env.example`, `.gitattributes`, `app/salud.py`, `cocina/salud.py` y la parte de Docker del README. | | `.gitignore` ignoraba `.env.example` por la regla `.env.*`; agregó la excepción. La imagen sin root de nginx cambió de nombre en Docker Hub (`nginx/` en vez de `nginxinc/`). |
| 4 | Probar el despliegue | No pudo levantar contenedores en su propio entorno (sin acceso a Docker Hub). La primera ejecución real fue en la laptop, con `docker compose up -d --build`, escrito por el integrante. | | Limitación de la herramienta. |
| 5 | Evidencias | Escribió `scripts/evidencia-1..4.ps1` y `scripts/avisos_ws.py`. El integrante los ejecutó en su laptop; la IA leyó los resultados. | | La prueba de avisos mostraba el ID del contenedor en vez de su nombre; se corrigió y se volvió a correr la evidencia 1. |
| 6 | Diagrama de despliegue | Hizo el borrador de `docs/despliegue.md` (Mermaid e imagen). | | |
| 7 | Git | Su comando para clonar el repo en la laptop fue interrumpido y dejó la carpeta a medias; la completó con `git fetch`. Indicó los comandos para hacer los commits. | | |
| 8 | Redactar los ADR | No los redactó completos, por la regla de la consigna (los ADR son trabajo del equipo). Redactó Contexto, Decisión, Evidencia y Estado de los 3 ADR con hechos del código y cifras copiadas de las evidencias. Dejó Alternativas, Justificación, Relación con los escenarios de calidad y Consecuencias para el equipo, con preguntas guía. | | |

**Control humano:** <!-- completen: quién tomó cada decisión, quién ejecutó los
comandos, quién hizo los commits y el push, qué revisaron ustedes. -->
