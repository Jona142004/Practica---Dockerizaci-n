import asyncio
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from psycopg import OperationalError
from psycopg_pool import PoolTimeout

from .almacen import AlmacenPostgres, crear_almacen, escuchar_listos
from .avisos import avisar_pedido_listo, manager
from .avisos import router as router_avisos
from .cliente_cocina import crear_procesador
from .estadisticas import router as router_estadisticas
from .pagina import router as router_pagina
from .pedidos import datos_invalidos, router


# Los mensajes INFO de la app (por ejemplo, la escucha de avisos) salen en
# `docker compose logs`. Uvicorn configura sus propios registros aparte.
logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s [%(name)s] %(message)s")
logger = logging.getLogger(__name__)


@asynccontextmanager
async def ciclo_de_vida(app: FastAPI) -> AsyncIterator[None]:
    # Los avisos WebSocket se envían desde hilos; necesitan este bucle.
    manager.bucle = asyncio.get_running_loop()

    # ALMACEN=postgres en Docker; sin la variable, memoria (como antes).
    almacen = crear_almacen()
    app.state.almacen = almacen
    escucha = None
    if isinstance(almacen, AlmacenPostgres):
        # Espera a la base y crea la tabla. Si falla, la API no arranca y
        # Docker la reinicia (restart: unless-stopped).
        await asyncio.to_thread(almacen.abrir)
        # Con varias réplicas, el pedido se prepara en una y las páginas pueden
        # estar conectadas a otra. La réplica que termina publica el aviso en
        # PostgreSQL (NOTIFY) y todas lo reenvían a sus páginas (LISTEN).
        al_listo = almacen.notificar_listo
        escucha = asyncio.create_task(escuchar_listos(almacen.conninfo, manager.broadcast))
        logger.info("Pedidos en PostgreSQL")
    else:
        # En memoria cada proceso es independiente: avisa solo a sus páginas.
        al_listo = avisar_pedido_listo
        logger.info("Pedidos en memoria")

    # Cada pedido nuevo se envía por TCP al servicio de cocina. Cuando cocina
    # lo deja listo, el procesador llama a al_listo desde su hilo.
    app.state.procesar_pedido = crear_procesador(almacen, al_listo=al_listo)
    try:
        yield
    finally:
        if escucha is not None:
            escucha.cancel()
        if isinstance(almacen, AlmacenPostgres):
            await asyncio.to_thread(almacen.cerrar)


async def base_no_disponible(_request: Request, error: Exception) -> JSONResponse:
    # Sin base de datos no se pueden leer ni guardar pedidos: 503 en vez de 500.
    logger.warning("Base de datos no disponible: %s", error)
    return JSONResponse(status_code=503, content={"detail": "Base de datos no disponible"})


app = FastAPI(title="Pedidos de cafetería", lifespan=ciclo_de_vida)
app.add_exception_handler(RequestValidationError, datos_invalidos)
app.add_exception_handler(OperationalError, base_no_disponible)
app.add_exception_handler(PoolTimeout, base_no_disponible)
app.include_router(router)
app.include_router(router_pagina)
app.include_router(router_avisos)
app.include_router(router_estadisticas)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}
