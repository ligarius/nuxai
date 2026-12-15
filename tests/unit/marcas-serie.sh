#!/usr/bin/env bash
# Las pruebas que manejan una VM por la consola serie esperan marcas como
# `ESCRITORIO=si`. La terminal repite cada orden enviada, así que si la orden
# lleva la marca entera, la espera se cumple con el eco y no con la respuesta
# (#130). Las marcas se escriben partidas en lo que se envía: ESCRI""TORIO=si.
#
# Esta prueba busca, en cada script que usa esperar(), las marcas esperadas de
# la forma r"NOMBRE=(...)" y falla si NOMBRE= seguido de una letra o cifra
# aparece fuera de las propias líneas esperar(). `NOMBRE=$(...)` o
# `NOMBRE=$var` no cuentan: el eco no coincide con (\w+) ni con (\d+).
# Uso: tests/unit/marcas-serie.sh [archivo...]
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
if [ $# -eq 0 ]; then
  mapfile -t archivos < <(cd "$raiz" && grep -rlE 'esperar\(r?"' tests scripts | sort)
  set -- "${archivos[@]/#/$raiz/}"
fi

python3 -I - "$@" <<'PY'
import re
import sys

fallos = 0
revisados = 0
for ruta in sys.argv[1:]:
    lineas = open(ruta, encoding="utf-8").read().splitlines()
    marcas = set()
    for linea in lineas:
        for m in re.finditer(r'esperar\(r?"([A-Z][A-Z0-9_-]*)=\(', linea):
            marcas.add(m.group(1))
    revisados += 1
    for marca in sorted(marcas):
        for n, linea in enumerate(lineas, 1):
            if "esperar(" in linea or linea.lstrip().startswith("#"):
                continue
            if re.search(re.escape(marca) + r"=[A-Za-z0-9_]", linea):
                print(f"[marcas-serie] FALLA: {ruta}:{n}: la orden lleva la marca {marca}= entera "
                      f"y el eco de la terminal cumpliría la espera")
                fallos += 1
if fallos:
    sys.exit(1)
print(f"[marcas-serie] OK: {revisados} script(s) sin marcas esperadas enteras en lo que envían")
PY
