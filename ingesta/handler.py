"""Lambda de ingesta diaria: API de XM → S3 (Parquet particionado por año/mes).

Cada corrida vuelve a bajar los últimos DIAS_REPASO días, los une con lo que ya
está en el mes y quita fechas repetidas (XM corrige datos recientes). Si un mes
no existe todavía, lo crea. Con {"desde": "2015-01-01"} en el evento hace la
carga histórica completa.

Llama la API de XM directamente (sin pydataxm ni pandas) y escribe con pyarrow,
que viene de la capa AWS SDK for pandas. El paquete queda en un solo archivo.

Corrige dos fallas del script anterior: reescribía el archivo del mes solo con
los días nuevos (perdía los anteriores) y dejaba fechas duplicadas.
"""
import io
import json
import os
import urllib.request
from collections import defaultdict
from datetime import date, datetime, timedelta, timezone

import boto3
import pyarrow as pa
import pyarrow.parquet as pq

BUCKET = os.environ["BUCKET"]
RAW_PREFIX = "data/raw/embalse_guatape/"
METADATA_KEY = RAW_PREFIX + "_metadata/ultima_descarga.txt"
CODIGO_EMBALSE = os.environ.get("CODIGO_EMBALSE", "PENOL")
DIAS_REPASO = int(os.environ.get("DIAS_REPASO", "45"))
URL_XM = "https://servapibi.xm.com.co/daily"
METRICA = "VoluUtilDiarMasa"
VARIABLE = "volumen_util_m3"
TRAMO_DIAS = 30  # la API de XM entrega máximo ~30 días por consulta diaria

# Mismo esquema que los archivos históricos (los escribía pandas)
ESQUEMA = pa.schema([
    ("Id", pa.large_string()),
    ("Name", pa.large_string()),
    ("Value", pa.float64()),
    ("Date", pa.timestamp("ns")),
])

s3 = boto3.client("s3")


def consultar_xm(desde: date, hasta: date) -> dict:
    """Devuelve {fecha: valor} del volumen útil diario del embalse."""
    valores = {}
    inicio = desde
    while inicio <= hasta:
        fin = min(inicio + timedelta(days=TRAMO_DIAS - 1), hasta)
        cuerpo = json.dumps({
            "MetricId": METRICA, "Entity": "Embalse", "Filter": [CODIGO_EMBALSE],
            "StartDate": inicio.isoformat(), "EndDate": fin.isoformat(),
        }).encode()
        pedido = urllib.request.Request(URL_XM, data=cuerpo, headers={"Content-Type": "application/json"})
        with urllib.request.urlopen(pedido, timeout=60) as r:
            for item in json.load(r).get("Items", []):
                for ent in item.get("DailyEntities", []):
                    if ent.get("Name") == CODIGO_EMBALSE and ent.get("Value") is not None:
                        valores[date.fromisoformat(item["Date"][:10])] = float(ent["Value"])
        inicio = fin + timedelta(days=1)
    return valores


def _clave(anio: int, mes: int) -> str:
    return f"{RAW_PREFIX}{VARIABLE}/year={anio}/month={mes:02d}/data.parquet"


def _leer_mes(clave: str) -> dict:
    try:
        cuerpo = s3.get_object(Bucket=BUCKET, Key=clave)["Body"].read()
    except s3.exceptions.NoSuchKey:
        return {}
    filas = pq.read_table(io.BytesIO(cuerpo)).to_pylist()
    return {f["Date"].date(): f["Value"] for f in filas}


def guardar(valores: dict) -> int:
    por_mes = defaultdict(dict)
    for dia, v in valores.items():
        por_mes[(dia.year, dia.month)][dia] = v
    for (anio, mes), nuevos in sorted(por_mes.items()):
        clave = _clave(anio, mes)
        unido = {**_leer_mes(clave), **nuevos}  # lo nuevo reemplaza lo anterior
        dias = sorted(unido)
        tabla = pa.table({
            "Id": ["Embalse"] * len(dias),
            "Name": [CODIGO_EMBALSE] * len(dias),
            "Value": [unido[d] for d in dias],
            "Date": [datetime(d.year, d.month, d.day) for d in dias],
        }, schema=ESQUEMA)
        buf = io.BytesIO()
        pq.write_table(tabla, buf)
        s3.put_object(Bucket=BUCKET, Key=clave, Body=buf.getvalue())
    return len(por_mes)


def handler(event=None, context=None):
    event = event or {}
    hoy = datetime.now(timezone.utc).date()
    desde = date.fromisoformat(event["desde"]) if event.get("desde") else hoy - timedelta(days=DIAS_REPASO)
    print(f"[ingesta] {desde} -> {hoy}")

    valores = consultar_xm(desde, hoy)
    if not valores:
        raise RuntimeError("XM no devolvió volumen útil: revisar la API")
    meses = guardar(valores)
    ultima = max(valores)
    s3.put_object(Bucket=BUCKET, Key=METADATA_KEY, Body=ultima.isoformat().encode())
    resumen = {"desde": desde.isoformat(), "ultima_fecha": ultima.isoformat(), "dias": len(valores), "meses": meses}
    print(json.dumps(resumen))
    return resumen


if __name__ == "__main__":
    import sys

    print(handler(json.loads(sys.argv[1]) if len(sys.argv) > 1 else {}))
