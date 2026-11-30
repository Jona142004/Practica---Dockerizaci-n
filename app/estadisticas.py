# Código generado con IA (Claude Code, modelo Claude Opus 5.5).
# Ver docs/bitacora-ia.md.

from fastapi import APIRouter, Request

from .pedidos import almacen_de


router = APIRouter()


@router.get("/estadisticas")
def estadisticas(solicitud: Request) -> dict[str, object]:
    # El almacén cuenta los pedidos listos y suma sus totales con Decimal
    # (con float, 0.10 + 0.20 da 0.30000000000000004).
    listos, importe = almacen_de(solicitud).estadisticas()
    return {"pedidos_listos": listos, "importe_total": f"{importe:.2f}"}
