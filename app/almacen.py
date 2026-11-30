"""Dónde se guardan los pedidos.

Hay dos almacenes con los mismos métodos:

- ``AlmacenMemoria``: diccionarios dentro del proceso. Es el comportamiento de
  la práctica anterior; lo usan las pruebas y sirve para mostrar qué pasa al
  escalar la API con los pedidos en memoria.
- ``AlmacenPostgres``: una tabla en PostgreSQL. Los pedidos sobreviven a los
  reinicios y todas las réplicas de la API ven los mismos datos.

La variable de entorno ``ALMACEN`` (``memoria`` o ``postgres``) elige cuál usa
la API; ver ``crear_almacen``.
"""

import json
import logging
import os
import socket
from collections.abc import Awaitable, Callable
from decimal import Decimal
from pathlib import Path
from threading import Lock
from uuid import UUID, uuid4

from .modelos import PedidoNuevo


logger = logging.getLogger(__name__)

# Canal de PostgreSQL por el que una réplica avisa a las demás que un pedido
# quedó listo (LISTEN/NOTIFY).
CANAL_LISTOS = "pedidos_listos"


class ClaveReutilizada(Exception):
    """La Idempotency-Key ya se usó con datos diferentes."""


def preparar_pedido(datos: PedidoNuevo, pedido_id: str) -> dict[str, object]:
    productos = []
    total_centavos = 0
    for producto in datos.productos:
        precio = f"{producto.precio:.2f}"
        total_centavos += producto.cantidad * int(producto.precio * 100)
        productos.append({
            "nombre": producto.nombre,
            "cantidad": producto.cantidad,
            "precio": precio,
        })

    unidades, centavos = divmod(total_centavos, 100)
    return {
        "id": pedido_id,
        "cliente": datos.cliente,
        "productos": productos,
        "total": f"{unidades}.{centavos:02d}",
        "estado": "pendiente",
    }


class AlmacenMemoria:
    """Pedidos en diccionarios del proceso, protegidos por un bloqueo."""

    def __init__(
        self,
        pedidos: dict[str, dict[str, object]],
        claves: dict[str, tuple[PedidoNuevo, str]],
        bloqueo: Lock,
    ) -> None:
        self.pedidos = pedidos
        self.claves = claves
        self.bloqueo = bloqueo

    def crear(self, clave: str, datos: PedidoNuevo) -> tuple[dict[str, object], bool]:
        """Devuelve ``(pedido, es_nuevo)``. Con una clave repetida devuelve el pedido original."""
        with self.bloqueo:
            registro = self.claves.get(clave)
            if registro is not None:
                datos_originales, pedido_id = registro
                if datos != datos_originales:
                    raise ClaveReutilizada(clave)
                return self.pedidos[pedido_id], False

            pedido_id = str(uuid4())
            pedido = preparar_pedido(datos, pedido_id)
            self.pedidos[pedido_id] = pedido
            self.claves[clave] = (datos, pedido_id)
            return pedido, True

    def obtener(self, pedido_id: str) -> dict[str, object] | None:
        return self.pedidos.get(pedido_id)

    def listar(self) -> list[dict[str, object]]:
        with self.bloqueo:
            return list(self.pedidos.values())

    def marcar_en_cocina(self, pedido_id: str) -> dict[str, object]:
        with self.bloqueo:
            pedido = {**self.pedidos[pedido_id], "estado": "en_cocina"}
            self.pedidos[pedido_id] = pedido
            return pedido

    def marcar_listo(self, pedido_id: str, factura: str, cobro: str) -> dict[str, object]:
        with self.bloqueo:
            listo = {**self.pedidos[pedido_id], "estado": "listo", "factura": factura, "cobro": cobro}
            listo.pop("error", None)
            self.pedidos[pedido_id] = listo
            return listo

    def marcar_error_cocina(self, pedido_id: str, error: str) -> None:
        with self.bloqueo:
            self.pedidos[pedido_id] = {**self.pedidos[pedido_id], "estado": "error_cocina", "error": error}

    def marcar_error_si_no_listo(self, pedido_id: str) -> None:
        with self.bloqueo:
            pedido = self.pedidos[pedido_id]
            if pedido["estado"] != "listo":
                self.pedidos[pedido_id] = {**pedido, "estado": "error_cocina"}

    def estadisticas(self) -> tuple[int, Decimal]:
        # Se copian los pedidos listos dentro del bloqueo porque el hilo de
        # cocina puede cambiar el almacén mientras se recorre.
        with self.bloqueo:
            listos = [p for p in self.pedidos.values() if p["estado"] == "listo"]
        # "total" es texto con dos decimales; Decimal suma sin errores de redondeo.
        return len(listos), sum((Decimal(p["total"]) for p in listos), Decimal("0"))


ESQUEMA = """
CREATE TABLE IF NOT EXISTS pedidos (
    orden               bigserial,
    id                  uuid PRIMARY KEY,
    cliente             text NOT NULL,
    productos           jsonb NOT NULL,
    total               numeric NOT NULL,
    estado              text NOT NULL,
    factura             text,
    cobro               text,
    error               text,
    clave_idempotencia  text NOT NULL UNIQUE,
    solicitud           jsonb NOT NULL,
    creado_en           timestamptz NOT NULL DEFAULT now(),
    actualizado_en      timestamptz NOT NULL DEFAULT now()
)
"""

COLUMNAS = "id, cliente, productos, total, estado, factura, cobro, error"


def _a_pedido(fila: dict[str, object]) -> dict[str, object]:
    """Convierte una fila de la tabla al mismo JSON que devolvía la versión en memoria."""
    pedido: dict[str, object] = {
        "id": str(fila["id"]),
        "cliente": fila["cliente"],
        "productos": fila["productos"],
        "total": f"{fila['total']:.2f}",
        "estado": fila["estado"],
    }
    for campo in ("factura", "cobro", "error"):
        if fila[campo] is not None:
            pedido[campo] = fila[campo]
    return pedido


def _es_uuid(texto: str) -> bool:
    try:
        UUID(texto)
    except ValueError:
        return False
    return True


class AlmacenPostgres:
    """Pedidos en la tabla ``pedidos`` de PostgreSQL, compartida por todas las réplicas."""

    def __init__(self, conninfo: str, conexiones_max: int = 10) -> None:
        from psycopg.rows import dict_row
        from psycopg_pool import ConnectionPool

        self.conninfo = conninfo
        # check= comprueba cada conexión antes de usarla: si la base se
        # reinició, el pool descarta la conexión rota y abre otra.
        self.pool = ConnectionPool(
            conninfo,
            min_size=1,
            max_size=conexiones_max,
            # Si la base no responde, la petición falla a los 5 s (503) en vez
            # de quedarse esperando.
            timeout=5,
            open=False,
            check=ConnectionPool.check_connection,
            kwargs={"row_factory": dict_row},
        )

    def abrir(self, espera: float = 30) -> None:
        """Espera a que la base responda y crea la tabla si no existe."""
        self.pool.open(wait=True, timeout=espera)
        with self.pool.connection() as conn:
            # Las réplicas arrancan a la vez: el candado evita que dos
            # CREATE TABLE IF NOT EXISTS choquen.
            conn.execute("SELECT pg_advisory_xact_lock(4247)")
            conn.execute(ESQUEMA)

    def cerrar(self) -> None:
        self.pool.close()

    def crear(self, clave: str, datos: PedidoNuevo) -> tuple[dict[str, object], bool]:
        from psycopg.types.json import Jsonb

        pedido_id = str(uuid4())
        pedido = preparar_pedido(datos, pedido_id)
        with self.pool.connection() as conn:
            # La restricción UNIQUE de la clave resuelve los reintentos aunque
            # lleguen a réplicas distintas: solo un INSERT gana.
            fila = conn.execute(
                """
                INSERT INTO pedidos (id, cliente, productos, total, estado,
                                     clave_idempotencia, solicitud)
                VALUES (%s, %s, %s, %s, %s, %s, %s)
                ON CONFLICT (clave_idempotencia) DO NOTHING
                RETURNING id
                """,
                (
                    pedido_id, pedido["cliente"], Jsonb(pedido["productos"]),
                    Decimal(str(pedido["total"])), pedido["estado"], clave,
                    Jsonb(datos.model_dump(mode="json")),
                ),
            ).fetchone()
            if fila is not None:
                return pedido, True

            existente = conn.execute(
                f"SELECT {COLUMNAS}, solicitud FROM pedidos WHERE clave_idempotencia = %s",
                (clave,),
            ).fetchone()

        # Se comparan los datos ya validados, como en la versión en memoria:
        # "2.50" y 2.5 cuentan como el mismo precio.
        if PedidoNuevo.model_validate(existente["solicitud"]) != datos:
            raise ClaveReutilizada(clave)
        return _a_pedido(existente), False

    def obtener(self, pedido_id: str) -> dict[str, object] | None:
        if not _es_uuid(pedido_id):
            return None
        with self.pool.connection() as conn:
            fila = conn.execute(f"SELECT {COLUMNAS} FROM pedidos WHERE id = %s", (pedido_id,)).fetchone()
        return None if fila is None else _a_pedido(fila)

    def listar(self) -> list[dict[str, object]]:
        with self.pool.connection() as conn:
            filas = conn.execute(f"SELECT {COLUMNAS} FROM pedidos ORDER BY orden").fetchall()
        return [_a_pedido(fila) for fila in filas]

    def _actualizar(self, sql: str, parametros: tuple) -> dict[str, object] | None:
        with self.pool.connection() as conn:
            fila = conn.execute(sql, parametros).fetchone()
        return None if fila is None else _a_pedido(fila)

    def marcar_en_cocina(self, pedido_id: str) -> dict[str, object]:
        return self._actualizar(
            f"UPDATE pedidos SET estado = 'en_cocina', actualizado_en = now() "
            f"WHERE id = %s RETURNING {COLUMNAS}",
            (pedido_id,),
        )

    def marcar_listo(self, pedido_id: str, factura: str, cobro: str) -> dict[str, object]:
        return self._actualizar(
            f"UPDATE pedidos SET estado = 'listo', factura = %s, cobro = %s, error = NULL, "
            f"actualizado_en = now() WHERE id = %s RETURNING {COLUMNAS}",
            (factura, cobro, pedido_id),
        )

    def marcar_error_cocina(self, pedido_id: str, error: str) -> None:
        self._actualizar(
            f"UPDATE pedidos SET estado = 'error_cocina', error = %s, actualizado_en = now() "
            f"WHERE id = %s RETURNING {COLUMNAS}",
            (error, pedido_id),
        )

    def marcar_error_si_no_listo(self, pedido_id: str) -> None:
        self._actualizar(
            f"UPDATE pedidos SET estado = 'error_cocina', actualizado_en = now() "
            f"WHERE id = %s AND estado <> 'listo' RETURNING {COLUMNAS}",
            (pedido_id,),
        )

    def estadisticas(self) -> tuple[int, Decimal]:
        with self.pool.connection() as conn:
            fila = conn.execute(
                "SELECT count(*) AS listos, coalesce(sum(total), 0) AS importe "
                "FROM pedidos WHERE estado = 'listo'"
            ).fetchone()
        return fila["listos"], Decimal(fila["importe"])

    def notificar_listo(self, pedido: dict[str, object]) -> None:
        """Publica en PostgreSQL que el pedido quedó listo; cada réplica lo reenvía a sus páginas.

        Tiene la firma que espera ``crear_procesador(..., al_listo=...)``.
        """
        mensaje = json.dumps({"id": pedido["id"], "estado": pedido["estado"]})
        with self.pool.connection() as conn:
            conn.execute("SELECT pg_notify(%s, %s)", (CANAL_LISTOS, mensaje))


async def escuchar_listos(
    conninfo: str, al_recibir: Callable[[dict[str, object]], Awaitable[object]]
) -> None:
    """Escucha el canal de pedidos listos y llama a ``al_recibir`` con cada aviso.

    Corre en cada réplica mientras la API esté encendida. Si se corta la
    conexión (por ejemplo, porque la base se reinició), vuelve a conectarse.
    Los avisos que lleguen mientras está desconectada se pierden: la página los
    recupera al pulsar Actualizar o al recargar.
    """
    import asyncio

    import psycopg

    while True:
        try:
            async with await psycopg.AsyncConnection.connect(conninfo, autocommit=True) as conn:
                await conn.execute(f"LISTEN {CANAL_LISTOS}")
                logger.info("Escuchando el canal %s de PostgreSQL", CANAL_LISTOS)
                async for aviso in conn.notifies():
                    try:
                        await al_recibir(json.loads(aviso.payload))
                    except Exception:
                        logger.exception("No se pudo reenviar el aviso %s", aviso.payload)
        except asyncio.CancelledError:
            raise
        except Exception as error:
            logger.warning("Se cortó la escucha de avisos (%s); reintento en 2 s", error)
            await asyncio.sleep(2)


def conninfo_desde_entorno() -> str:
    """Arma la conexión a PostgreSQL con DB_HOST, DB_PUERTO, DB_NOMBRE, DB_USUARIO y la contraseña.

    La contraseña sale de DB_PASSWORD o, si no está, del archivo DB_PASSWORD_FILE
    (en Docker, el que genera el contenedor ``secretos``).
    """
    from psycopg.conninfo import make_conninfo

    clave = os.environ.get("DB_PASSWORD") or None
    archivo = os.environ.get("DB_PASSWORD_FILE")
    if clave is None and archivo:
        clave = Path(archivo).read_text(encoding="utf-8").strip()
    return make_conninfo(
        host=os.environ.get("DB_HOST", "127.0.0.1"),
        port=os.environ.get("DB_PUERTO", "5432"),
        dbname=os.environ.get("DB_NOMBRE", "campusbite"),
        user=os.environ.get("DB_USUARIO", "campusbite"),
        password=clave,
        connect_timeout=5,
        client_encoding="utf8",
        # Así cada réplica se distingue en pg_stat_activity.
        application_name=f"campusbite-api-{socket.gethostname()}",
    )


# Almacén en memoria por defecto (pruebas y ALMACEN=memoria).
pedidos: dict[str, dict[str, object]] = {}
claves_idempotencia: dict[str, tuple[PedidoNuevo, str]] = {}
bloqueo_pedidos = Lock()
almacen_memoria = AlmacenMemoria(pedidos, claves_idempotencia, bloqueo_pedidos)


def crear_almacen() -> AlmacenMemoria | AlmacenPostgres:
    tipo = os.environ.get("ALMACEN", "memoria").strip().lower()
    if tipo == "postgres":
        return AlmacenPostgres(conninfo_desde_entorno())
    if tipo != "memoria":
        raise ValueError(f"ALMACEN debe ser 'memoria' o 'postgres', no {tipo!r}")
    return almacen_memoria
