#!/usr/bin/env python3
"""Junta los metadatos del modelo y las mediciones de cada perfil en un JSON.

Uso: juntar.py META.env REPO RES_4G.json RES_8G.json
"""

import json
import shlex
import sys


def leer_env(ruta: str) -> dict[str, str]:
    valores = {}
    with open(ruta, encoding="utf-8") as f:
        for linea in f:
            clave, _, valor = linea.strip().partition("=")
            if clave:
                valores[clave] = " ".join(shlex.split(valor))
    return valores


def leer_json(ruta: str) -> dict:
    try:
        with open(ruta, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, json.JSONDecodeError) as e:
        return {"error": f"sin resultado: {e}"}


def main() -> int:
    meta = leer_env(sys.argv[1])
    resultado = {
        "repo": sys.argv[2],
        "revision": meta.get("REVISION"),
        "archivo": meta.get("ARCHIVO"),
        "sha256": meta.get("SHA256"),
        "tamano_bytes": int(meta.get("TAMANO") or 0),
        "licencia": meta.get("LICENCIA"),
        "modelo_base": meta.get("MODELO_BASE"),
        "perfiles": {"4g_2cpu": leer_json(sys.argv[3]), "8g_4cpu": leer_json(sys.argv[4])},
    }
    json.dump(resultado, sys.stdout, ensure_ascii=False, indent=1)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
