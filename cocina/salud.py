"""Chequeo de salud de cocina para Docker (``python -m cocina.salud``).

Abre una conexión TCP al servidor del propio contenedor y pide un resumen,
igual que haría la API. Termina con 0 si cocina responde ``ok`` y con 1 si no.
"""

import json
import os
import socket
import sys


def main() -> int:
    puerto = int(os.environ.get("COCINA_PUERTO", "9000"))
    try:
        with socket.create_connection(("127.0.0.1", puerto), timeout=2) as conexion:
            conexion.sendall(b'{"tipo": "resumen"}\n')
            linea = conexion.makefile("rb").readline()
        estado = json.loads(linea).get("estado")
    except (OSError, ValueError) as error:
        print(f"Cocina no responde: {error}")
        return 1
    if estado != "ok":
        print(f"Cocina respondió {estado!r}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
