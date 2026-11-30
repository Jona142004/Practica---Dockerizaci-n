"""Chequeo de salud de la API para Docker (``python -m app.salud``).

Pide ``GET /health`` al Uvicorn del propio contenedor. Termina con código 0 si
responde 200 y con 1 si no, que es lo que espera el ``healthcheck`` de Compose.
"""

import os
import sys
import urllib.request


def main() -> int:
    puerto = os.environ.get("UVICORN_PORT", "8000")
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{puerto}/health", timeout=2) as respuesta:
            return 0 if respuesta.status == 200 else 1
    except OSError as error:
        print(f"La API no responde: {error}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
