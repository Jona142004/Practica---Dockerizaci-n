# Imagen de la API de CampusBite (REST + WebSocket + cliente TCP de cocina).

# Versión exacta de la imagen base: el build sale igual hoy y el día de la defensa.
FROM python:3.13.18-slim-trixie

# Sin archivos .pyc, logs sin búfer (salen al instante en `docker compose logs`)
# y pip sin caché, para que la imagen no guarde lo que no usa.
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /srv

# 1. Dependencias primero. Docker reutiliza esta capa mientras requirements.txt
#    no cambie, así que tocar el código no vuelve a instalar nada.
COPY requirements.txt .
RUN pip install -r requirements.txt

# 2. Usuario sin privilegios, sin shell de inicio ni carpeta personal.
RUN useradd --system --uid 10001 --no-create-home --shell /usr/sbin/nologin campusbite

# 3. El código va al final porque es lo que más cambia.
COPY app/ app/

USER campusbite

# Uvicorn lee estas variables; Compose cambia el puerto con API_PUERTO.
ENV UVICORN_HOST=0.0.0.0 \
    UVICORN_PORT=8000
EXPOSE 8000
CMD ["uvicorn", "app.main:app"]
