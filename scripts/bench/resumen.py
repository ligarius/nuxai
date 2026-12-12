#!/usr/bin/env python3
"""Tabla Markdown con los resultados de medir-modelo.sh.

Uso: resumen.py DIR   (lee DIR/*.json)
"""

import glob
import json
import os
import sys


def v(d: dict, clave: str) -> str:
    valor = d.get(clave)
    return "—" if valor is None else str(valor)


def main() -> int:
    filas = []
    respuestas = []
    for ruta in sorted(glob.glob(os.path.join(sys.argv[1], "*.json"))):
        with open(ruta, encoding="utf-8") as f:
            r = json.load(f)
        mb = round(r["tamano_bytes"] / 2**20)
        for nombre, p in r["perfiles"].items():
            s = p.get("servidor", {})
            n = p.get("servidor_sin_repack", {})
            filas.append(
                f"| {r['archivo']} | {r['licencia']} | {mb} | {nombre} | "
                f"{v(p, 'pp512_tps')} | {v(p, 'tg128_tps')} | "
                f"{v(s, 'anon_mib')} | {v(s, 'pico_mib')} | {v(s, 'gen_tps')} | "
                f"{v(n, 'anon_mib')} | {v(n, 'gen_tps')} | {v(s, 'carga_s')} | "
                f"{p.get('error', 'ok')} |"
            )
        s8 = r["perfiles"].get("8g_4cpu", {}).get("servidor", {})
        texto = s8.get("respuesta") or s8.get("respuesta_error") or "(sin respuesta)"
        respuestas.append(
            f"### {r['archivo']}\n\n`{r['repo']}@{r['revision']}`, "
            f"sha256 `{r['sha256']}`\n\n> " + texto.replace("\n", "\n> ")
        )
    print(
        "| Archivo | Licencia | MiB | Perfil | prompt t/s | gen t/s | anónima MiB | pico RSS MiB "
        "| gen t/s servidor | anónima sin repack MiB | gen t/s sin repack | carga s | estado |"
    )
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    print("\n".join(filas))
    print("\n## Respuesta a la pregunta fija (perfil 8 GB, temperatura 0)\n")
    print("\n\n".join(respuestas))
    return 0


if __name__ == "__main__":
    sys.exit(main())
