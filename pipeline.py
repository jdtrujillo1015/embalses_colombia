"""Orquestador diario de los modelos (corre en GitHub Actions).

Reemplaza al SageMaker Pipeline: procesa los datos crudos que dejó la Lambda de
ingesta, entrena e infiere los cuatro modelos y publica el dashboard. Cada paso
es el mismo script de antes; los directorios que SageMaker montaba ahora son
carpetas locales bajo ML_ROOT.

Uso:  BUCKET=... DASHBOARD_BUCKET=... python pipeline.py [--modelos hw,lstm]
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import boto3

AQUI = Path(__file__).resolve().parent / "modelos"
MODELOS = ["arima", "garch", "hw", "lstm"]
CURATED_KEY = "data/curated/embalse_guatape/volumen_curated.parquet"


def correr(script: str, env: dict) -> None:
    inicio = time.time()
    print(f"\n{'=' * 70}\n▶ {script}\n{'=' * 70}", flush=True)
    subprocess.run([sys.executable, str(AQUI / script)], env=env, check=True)
    print(f"✔ {script} ({time.time() - inicio:.0f} s)", flush=True)


def vaciar(carpeta: Path) -> None:
    shutil.rmtree(carpeta, ignore_errors=True)
    carpeta.mkdir(parents=True, exist_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--modelos", default=",".join(MODELOS))
    parser.add_argument("--sin-dashboard", action="store_true")
    args = parser.parse_args()

    bucket = os.environ["BUCKET"]
    raiz = Path(os.environ.get("ML_ROOT") or tempfile.mkdtemp(prefix="embalses_"))
    env = {**os.environ, "ML_ROOT": str(raiz), "PYTHONIOENCODING": "utf-8"}

    correr("procesamiento_guatape.py", env)

    curated = raiz / "input" / "curated" / "embalse_guatape"
    vaciar(curated)
    boto3.client("s3").download_file(bucket, CURATED_KEY, str(curated / "volumen_curated.parquet"))

    for m in [x.strip() for x in args.modelos.split(",") if x.strip()]:
        salida_modelo = raiz / "output" / "model"
        vaciar(salida_modelo)
        correr(f"entrenamiento_{m}.py", env)

        entrada_modelo = raiz / "input" / "model"
        shutil.rmtree(entrada_modelo, ignore_errors=True)
        shutil.copytree(salida_modelo, entrada_modelo)
        vaciar(raiz / "output" / "preds")
        correr(f"inferencia_{m}.py", env)

    if not args.sin_dashboard:
        correr("dashboard.py", env)

    print("\n✅ Pipeline completo")


if __name__ == "__main__":
    main()
