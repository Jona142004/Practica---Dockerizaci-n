# Imagen del servicio de cocina (servidor TCP, un JSON por línea).

# Misma base fija que la API.
FROM python:3.13.18-slim-trixie

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /srv

# Cocina solo usa la librería estándar de Python: no hay requirements que
# instalar, así que la única capa que cambia con el código es la del COPY.
RUN useradd --system --uid 10002 --no-create-home --shell /usr/sbin/nologin cocina

COPY cocina/ cocina/

USER cocina

# Dentro del contenedor escucha en todas sus interfaces; desde fuera solo se
# llega por la red interna de Compose.
ENV COCINA_HOST=0.0.0.0 \
    COCINA_PUERTO=9000
EXPOSE 9000

# docker stop manda SIGINT: servidor.py lo atiende como Ctrl+C y cierra limpio.
STOPSIGNAL SIGINT
CMD ["python", "-m", "cocina.servidor"]
