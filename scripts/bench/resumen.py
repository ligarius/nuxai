#!/usr/bin/env python3
"""Tabla Markdown con los resultados de medir-modelo.sh.

Uso: resumen.py DIR   (lee DIR/*.json)
"""

import glob
import json
import os
import sys


def celda(perfil: dict, clave: str) -> str:
    valor = perfil.get(clave)
    return "—" if valor is None else str(valor)


def main() -> int:
    filas = []
    respuestas = []
    for ruta in sorted(glob.glob(os.path.join(sys.argv[1], "*.json"))):
        with open(ruta, encoding="utf-8") as f:
            r = json.load(f)
        mb = round(r["tamano_bytes"] / 2**20)
        for nombre, p in r["perfiles"].items():
            estado = p.get("error", "ok")
            filas.append(
                f"| {r['archivo']} | {r['licencia']} | {mb} | {nombre} | "
                f"{celda(p, 'pp512_tps')} | {celda(p, 'tg128_tps')} | "
                f"{celda(p, 'pico_bench_mib')} | {celda(p, 'pico_server_mib')} | "
                f"{celda(p, 'anon_server_mib')} | "
                f"{celda(p, 'carga_s')} | {estado} |"
            )
        p8 = r["perfiles"].get("8g_4cpu", {})
        texto = p8.get("respuesta") or p8.get("respuesta_error") or "(sin respuesta)"
        respuestas.append(
            f"### {r['archivo']}\n\n`{r['repo']}@{r['revision']}`, "
            f"sha256 `{r['sha256']}`\n\n> " + texto.replace("\n", "\n> ")
        )
    print("| Archivo | Licencia | MiB | Perfil | prompt t/s | gen t/s | pico bench MiB "
          "| pico servidor MiB | anónima servidor MiB | carga s | estado |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    print("\n".join(filas))
    print("\n## Respuesta a la pregunta fija (perfil 8 GB, temperatura 0)\n")
    print("\n\n".join(respuestas))
    return 0


if __name__ == "__main__":
    sys.exit(main())
