# Proxy de CampusBite: nginx sin root (usuario nginx, uid 101), escucha en 8080.
FROM nginx/nginx-unprivileged:1.30.8-alpine3.24-slim

# Al arrancar, la imagen reemplaza ${API_HOST} y ${API_PUERTO} con las
# variables de entorno y deja el resultado en /etc/nginx/conf.d/default.conf.
COPY default.conf.template /etc/nginx/templates/default.conf.template
