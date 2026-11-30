"""Prueba de avisos WebSocket a través del proxy, como si hubiera varias páginas abiertas.

Se ejecuta dentro de un contenedor de la API, que ve al proxy por la red frontal:

    docker compose cp --index 1 scripts/avisos_ws.py api:/tmp/avisos_ws.py
    docker compose exec --index 1 api python /tmp/avisos_ws.py 4 4 8

Argumentos: páginas abiertas, pedidos a crear, segundos de espera y, opcional,
el nombre del contenedor donde corre (para mostrarlo en vez de su ID).
Abre las páginas (WebSocket a /ws), crea los pedidos por POST y cuenta qué
avisos de "pedido listo" recibe cada página.
"""

import asyncio
import json
import os
import socket
import sys
import urllib.request
import uuid

from websockets.asyncio.client import connect

PROXY = os.environ.get("PROXY", "proxy:8080")
PAGINAS = int(sys.argv[1]) if len(sys.argv) > 1 else 4
PEDIDOS = int(sys.argv[2]) if len(sys.argv) > 2 else 4
ESPERA = float(sys.argv[3]) if len(sys.argv) > 3 else 8.0
# Dentro de un contenedor, su propia IP se resuelve a su hostname (el ID del
# contenedor); con este argumento se muestra su nombre, por ejemplo campusbite-api-1.
PROPIO = sys.argv[4] if len(sys.argv) > 4 else None


def nombre(direccion: str | None) -> str:
    """'172.20.0.4:8000' -> 'campusbite-api-1' (el DNS de Docker resuelve la IP)."""
    if not direccion:
        return "?"
    ip = direccion.split(",")[-1].strip().rsplit(":", 1)[0]
    try:
        resuelto = socket.gethostbyaddr(ip)[0].split(".")[0]
    except OSError:
        return ip
    if PROPIO and resuelto == socket.gethostname():
        return PROPIO
    return resuelto


def crear_pedido(numero: int) -> tuple[str, str]:
    cuerpo = json.dumps({
        "cliente": f"Prueba WS {numero}",
        "productos": [{"nombre": "Cafe", "cantidad": 1, "precio": "1.00"}],
    }).encode()
    peticion = urllib.request.Request(
        f"http://{PROXY}/pedidos", data=cuerpo,
        headers={"Content-Type": "application/json", "Idempotency-Key": str(uuid.uuid4())},
    )
    with urllib.request.urlopen(peticion, timeout=10) as respuesta:
        return json.load(respuesta)["id"], nombre(respuesta.headers.get("X-Replica"))


async def main() -> None:
    paginas = []
    for _ in range(PAGINAS):
        ws = await connect(f"ws://{PROXY}/ws")
        paginas.append({"ws": ws, "replica": nombre(ws.response.headers.get("X-Replica")), "ids": set()})

    async def escuchar(pagina: dict) -> None:
        try:
            async for mensaje in pagina["ws"]:
                pagina["ids"].add(json.loads(mensaje)["id"])
        except Exception:
            pass

    escuchas = [asyncio.create_task(escuchar(p)) for p in paginas]
    creados = [await asyncio.to_thread(crear_pedido, i) for i in range(1, PEDIDOS + 1)]
    await asyncio.sleep(ESPERA)
    for tarea in escuchas:
        tarea.cancel()
    for pagina in paginas:
        await pagina["ws"].close()

    print(f"Pedidos creados: {len(creados)}")
    for pedido_id, replica in creados:
        print(f"  {pedido_id[:8]}  entró por {replica}")
    print(f"Páginas abiertas: {len(paginas)}")
    for numero, pagina in enumerate(paginas, 1):
        recibidos = sum(1 for pedido_id, _ in creados if pedido_id in pagina["ids"])
        print(f"  página {numero}: conectada a {pagina['replica']}, recibió {recibidos} de {len(creados)} avisos")


asyncio.run(main())
