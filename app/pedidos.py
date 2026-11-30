import logging
from collections.abc import Callable
from typing import Annotated

from fastapi import APIRouter, BackgroundTasks, Header, HTTPException, Request, Response, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.background import BackgroundTask

from .almacen import (  # noqa: F401 (pedidos y claves se reexportan para las pruebas)
    AlmacenMemoria,
    AlmacenPostgres,
    ClaveReutilizada,
    almacen_memoria,
    bloqueo_pedidos,
    claves_idempotencia,
    pedidos,
)
from .modelos import PedidoNuevo, TextoRequerido


logger = logging.getLogger(__name__)
router = APIRouter(prefix="/pedidos")


def almacen_de(solicitud: Request) -> AlmacenMemoria | AlmacenPostgres:
    """El almacén que eligió la app al arrancar; sin arranque (pruebas), el de memoria."""
    return getattr(solicitud.app.state, "almacen", almacen_memoria)


async def datos_invalidos(_request: Request, error: RequestValidationError) -> JSONResponse:
    detalles = [
        {"loc": detalle["loc"], "msg": detalle["msg"], "type": detalle["type"]}
        for detalle in error.errors()
    ]
    return JSONResponse(status_code=422, content={"detail": detalles})


async def procesar_en_segundo_plano(
    procesar: Callable[[str], object],
    almacen: AlmacenMemoria | AlmacenPostgres,
    pedido_id: str,
) -> None:
    try:
        await BackgroundTask(procesar, pedido_id)()
    except Exception:
        logger.exception("Fallo al procesar el pedido %s", pedido_id)
        try:
            await BackgroundTask(almacen.marcar_error_si_no_listo, pedido_id)()
        except Exception:
            logger.exception("Tampoco se pudo marcar el pedido %s como error_cocina", pedido_id)


@router.post(
    "",
    status_code=status.HTTP_201_CREATED,
    responses={
        200: {
            "model": dict[str, object],
            "description": "Pedido existente devuelto por idempotencia",
        },
        409: {"description": "Clave reutilizada con datos diferentes"},
    },
)
def crear_pedido(
    datos: PedidoNuevo,
    solicitud: Request,
    respuesta: Response,
    tareas: BackgroundTasks,
    clave: Annotated[TextoRequerido, Header(alias="Idempotency-Key")],
) -> dict[str, object]:
    almacen = almacen_de(solicitud)
    try:
        pedido, es_nuevo = almacen.crear(clave, datos)
    except ClaveReutilizada:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Idempotency-Key ya usada con datos diferentes",
        ) from None
    if not es_nuevo:
        respuesta.status_code = status.HTTP_200_OK
        return pedido

    procesar_pedido = getattr(solicitud.app.state, "procesar_pedido", None)
    if procesar_pedido is not None:
        tareas.add_task(procesar_en_segundo_plano, procesar_pedido, almacen, pedido["id"])
    return pedido


# Generado con IA (Claude Code). Ver docs/bitacora-ia.md.
@router.get("")
def listar_pedidos(solicitud: Request) -> list[dict[str, object]]:
    return almacen_de(solicitud).listar()


@router.get("/{id}")
def consultar_pedido(id: str, solicitud: Request) -> dict[str, object]:
    pedido = almacen_de(solicitud).obtener(id)
    if pedido is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Pedido no encontrado")
    return pedido
