#!/usr/bin/env python3
"""Lee la respuesta de la API de modelos de Hugging Face (?blobs=true) y
escribe en formato shell la revisión, el archivo, su SHA-256, tamaño y licencia.

Uso: resolver-hf.py API.json PATRON
Falla si no hay exactamente un archivo .gguf que contenga PATRON o si la API
no da su SHA-256 (sin suma no se usa el modelo, ADR 0013).
"""

import json
import shlex
import sys


def main() -> int:
    api_path, patron = sys.argv[1], sys.argv[2]
    with open(api_path, encoding="utf-8") as f:
        api = json.load(f)
    revision = api.get("sha")
    candidatos = [
        s
        for s in api.get("siblings", [])
        if s.get("rfilename", "").endswith(".gguf") and patron in s["rfilename"]
    ]
    if not revision or len(candidatos) != 1:
        nombres = [s["rfilename"] for s in candidatos]
        print(f"revisión={revision!r}; archivos que cumplen {patron!r}: {nombres}", file=sys.stderr)
        return 1
    archivo = candidatos[0]
    lfs = archivo.get("lfs") or {}
    sha256 = lfs.get("sha256")
    if not sha256 or len(sha256) != 64:
        print(f"la API no da el SHA-256 de {archivo['rfilename']}", file=sys.stderr)
        return 1
    tarjeta = api.get("cardData") or {}
    licencia = tarjeta.get("license") or "no declarada"
    if isinstance(licencia, list):
        licencia = ",".join(licencia)
    valores = {
        "REVISION": revision,
        "ARCHIVO": archivo["rfilename"],
        "SHA256": sha256,
        "TAMANO": str(lfs.get("size") or archivo.get("size") or 0),
        "LICENCIA": str(licencia),
        "MODELO_BASE": str(tarjeta.get("base_model") or ""),
    }
    for clave, valor in valores.items():
        print(f"{clave}={shlex.quote(valor)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
