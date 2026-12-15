#!/usr/bin/env python3
"""Rechaza dependencias de Rust que no estén en la lista aprobada.

Lee los paquetes de terceros de un Cargo.lock (los que tienen `source`) y
los compara con la primera columna de la tabla de
docs/development/dependencias-aprobadas.md. Falla (código 1) si:
  - un crate no está en la lista: una dependencia nueva, o un nombre
    parecido a uno real (slopsquatting), espera revisión humana;
  - un crate no viene de crates.io (git u otro registro), aunque su nombre
    esté en la lista.
La aprobación es por nombre: subir de versión un crate ya aprobado no la
necesita (lo cubren el Cargo.lock y cargo audit).

Uso: scripts/ci/dependencias-aprobadas.py [Cargo.lock] [lista.md]
Solo biblioteca estándar de Python 3.
"""

import re
import sys

CRATES_IO = "registry+https://github.com/rust-lang/crates.io-index"
RE_FILA = re.compile(r"^\|\s*`([A-Za-z0-9_.-]+)`\s*\|")


def paquetes(lock):
    for bloque in lock.split("[[package]]")[1:]:
        nombre = re.search(r'^name = "([^"]+)"', bloque, re.M)
        version = re.search(r'^version = "([^"]+)"', bloque, re.M)
        fuente = re.search(r'^source = "([^"]+)"', bloque, re.M)
        if nombre and fuente:
            yield nombre.group(1), version.group(1) if version else "?", fuente.group(1)


def aprobados(lista):
    return {m.group(1) for linea in lista.splitlines() if (m := RE_FILA.match(linea))}


def main():
    ruta_lock = sys.argv[1] if len(sys.argv) > 1 else "Cargo.lock"
    ruta_lista = sys.argv[2] if len(sys.argv) > 2 else "docs/development/dependencias-aprobadas.md"
    with open(ruta_lock, encoding="utf-8") as f:
        lock = f.read()
    with open(ruta_lista, encoding="utf-8") as f:
        lista = aprobados(f.read())
    errores = []
    total = 0
    for nombre, version, fuente in paquetes(lock):
        total += 1
        if fuente != CRATES_IO:
            errores.append(f"{nombre} {version}: no viene de crates.io ({fuente})")
        elif nombre not in lista:
            errores.append(
                f"{nombre} {version}: no está en {ruta_lista}; "
                "una persona tiene que revisarlo y añadirlo con su repositorio oficial"
            )
    for e in errores:
        print(e)
    if errores:
        print(f"{len(errores)} dependencias sin aprobar")
        return 1
    print(f"{total} dependencias de terceros, todas aprobadas")
    return 0


if __name__ == "__main__":
    sys.exit(main())
