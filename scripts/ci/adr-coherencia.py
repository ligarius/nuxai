#!/usr/bin/env python3
"""Coherencia de los ADR y de los documentos que los citan.

Falla (código 1) si:
  1. un ADR no tiene una línea "- Estado:" válida (propuesto, aceptado,
     rechazado o "reemplazado por el ADR NNNN");
  2. un ADR reemplazado apunta a un sucesor que no existe o que no dice
     "Reemplaza: ADR NNNN", o un ADR dice "Reemplaza" a uno que no está
     marcado como reemplazado por él;
  3. un documento cita un ADR reemplazado (estándar de ingeniería: "ningún
     documento cita un ADR reemplazado"). Se admite en la misma línea que
     diga "reemplaz..." (mención histórica), en el propio ADR reemplazado y
     en el ADR que lo reemplaza;
  4. un documento cita un ADR que no existe;
  5. un documento atribuye a un ADR un estado distinto del suyo
     ("ADR 0015 (aceptado)" cuando el 0015 está propuesto).

Uso: scripts/ci/adr-coherencia.py [raíz del repo]
Solo biblioteca estándar de Python 3.
"""

import os
import re
import sys

ESTADOS = ("propuesto", "aceptado", "rechazado", "reemplazado")
RE_ARCHIVO = re.compile(r"^(\d{4})-.*\.md$")
RE_ESTADO = re.compile(r"^- Estado:\s*(.+)$", re.MULTILINE)
RE_REEMPLAZADO_POR = re.compile(r"reemplazado por el ADR (\d{4})", re.IGNORECASE)
RE_REEMPLAZA = re.compile(r"^- Reemplaza:\s*ADR (\d{4})", re.MULTILINE)
# "ADR 0004" en texto, o un enlace a "0004-algo.md" dentro de docs/decisions.
RE_CITA = re.compile(r"\bADR (\d{4})\b|(?:decisions/|\]\()(\d{4})-[a-z0-9-]+\.md")
RE_ESTADO_CITADO = re.compile(
    r"\bADR (\d{4})(?:\]\([^)]*\))?[\s,(]{0,3}"
    r"(propuest[oa]|aceptad[oa]|rechazad[oa]|reemplazad[oa])\b",
    re.IGNORECASE,
)
SALTAR = {".git", "target", "node_modules", "out"}


def leer_adrs(raiz):
    carpeta = os.path.join(raiz, "docs", "decisions")
    adrs = {}
    for nombre in sorted(os.listdir(carpeta)):
        m = RE_ARCHIVO.match(nombre)
        if not m or m.group(1) == "0000":
            continue
        ruta = os.path.join(carpeta, nombre)
        with open(ruta, encoding="utf-8") as f:
            texto = f.read()
        estado_m = RE_ESTADO.search(texto)
        estado = estado_m.group(1).strip() if estado_m else ""
        tipo = next((e for e in ESTADOS if estado.lower().startswith(e)), None)
        por = RE_REEMPLAZADO_POR.search(estado)
        adrs[m.group(1)] = {
            "ruta": ruta,
            "estado": estado,
            "tipo": tipo,
            "por": por.group(1) if por else None,
            "reemplaza": set(RE_REEMPLAZA.findall(texto)),
        }
    return adrs


def documentos(raiz):
    for base, dirs, archivos in os.walk(raiz):
        dirs[:] = [d for d in dirs if d not in SALTAR]
        for a in archivos:
            if a.endswith(".md"):
                yield os.path.join(base, a)


def revisar(raiz):
    adrs = leer_adrs(raiz)
    errores = []

    for num, a in adrs.items():
        if a["tipo"] is None:
            errores.append(f"{a['ruta']}: ADR {num} sin '- Estado:' válido ({a['estado'] or 'vacío'})")
        if a["tipo"] == "reemplazado":
            suc = a["por"]
            if not suc or suc not in adrs:
                errores.append(f"{a['ruta']}: ADR {num} reemplazado por un ADR que no existe ({suc})")
            elif num not in adrs[suc]["reemplaza"]:
                errores.append(f"{adrs[suc]['ruta']}: falta '- Reemplaza: ADR {num}'")
        for viejo in a["reemplaza"]:
            if viejo not in adrs or adrs[viejo]["por"] != num:
                errores.append(
                    f"{a['ruta']}: dice que reemplaza al ADR {viejo}, que no está "
                    f"marcado 'reemplazado por el ADR {num}'"
                )

    for ruta in documentos(raiz):
        propio = RE_ARCHIVO.match(os.path.basename(ruta))
        propio = propio.group(1) if propio and "decisions" in ruta else None
        with open(ruta, encoding="utf-8") as f:
            lineas = f.read().splitlines()
        rel = os.path.relpath(ruta, raiz)
        for n, linea in enumerate(lineas, 1):
            for m in RE_CITA.finditer(linea):
                num = m.group(1) or m.group(2)
                if num == "0000" or num == propio:
                    continue
                if num not in adrs:
                    errores.append(f"{rel}:{n}: cita el ADR {num}, que no existe")
                    continue
                a = adrs[num]
                if a["tipo"] != "reemplazado":
                    continue
                exento = (
                    "reemplaz" in linea.lower()
                    or (propio is not None and num in adrs.get(propio, {}).get("reemplaza", set()))
                )
                if not exento:
                    errores.append(
                        f"{rel}:{n}: cita el ADR {num}, reemplazado por el ADR {a['por']}"
                    )
            for m in RE_ESTADO_CITADO.finditer(linea):
                num, dicho = m.group(1), m.group(2).lower()[:-1]
                if num not in adrs or num == propio:
                    continue
                real = adrs[num]["tipo"]
                if real and not dicho.startswith(real[:-1]):
                    errores.append(
                        f"{rel}:{n}: dice que el ADR {num} está {m.group(2)}, pero está {real}"
                    )
    return errores


def main():
    raiz = sys.argv[1] if len(sys.argv) > 1 else "."
    errores = revisar(raiz)
    for e in errores:
        print(e)
    if errores:
        print(f"{len(errores)} incoherencias de ADR")
        return 1
    print("ADR coherentes")
    return 0


if __name__ == "__main__":
    sys.exit(main())
