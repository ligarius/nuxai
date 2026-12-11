#!/usr/bin/env python3
"""Genera la rejilla ASCII del fondo animado "09 · Ojo" (issue #81).

Convierte la foto de fondo de ojo de scikit-image (retina.jpg, Mikael
Häggström 2014, CC0 1.0) en 48 filas de 164 cifras hexadecimales (0 = negro,
f = blanco). El dibujo de los caracteres y los efectos están en ojo.js.

Salida: distro/fondo/usr/share/nuxai/fondo/rejilla.js
Uso: python3 scripts/build/generar-fondo-ojo.py [ruta-a-retina.jpg]
Requiere: python3-pil y, si no se da la ruta, python3-skimage.
"""
import json
import sys
from pathlib import Path

from PIL import Image

COLUMNAS, FILAS = 164, 48
ANCHO_CELDA, ALTO_CELDA = 7.8, 14  # proporción de un carácter monoespaciado


def foto() -> Path:
    if len(sys.argv) > 1:
        return Path(sys.argv[1])
    import skimage  # solo para encontrar la foto empaquetada

    return Path(skimage.__file__).parent / "data" / "retina.jpg"


def rejilla(ruta: Path) -> list:
    im = Image.open(ruta).convert("L")
    w, h = im.size
    alto = FILAS
    ancho = round(w / h * alto * ALTO_CELDA / ANCHO_CELDA)
    chica = im.resize((ancho, alto), Image.LANCZOS)
    lienzo = Image.new("L", (COLUMNAS, FILAS), 0)
    lienzo.paste(chica, (round((COLUMNAS - ancho) * 0.5), 0))
    digitos = "0123456789abcdef"
    return [
        "".join(digitos[min(15, lienzo.getpixel((x, y)) * 16 // 255)] for x in range(COLUMNAS))
        for y in range(FILAS)
    ]


if __name__ == "__main__":
    raiz = Path(__file__).resolve().parents[2]
    salida = raiz / "distro/fondo/usr/share/nuxai/fondo/rejilla.js"
    filas = rejilla(foto())
    texto = (
        "// Generado por scripts/build/generar-fondo-ojo.py; no editar a mano.\n"
        "// Foto: fondo de ojo, Mikael Häggström 2014, CC0 1.0 (vía scikit-image).\n"
        ".pragma library\n"
        f"var filas = {json.dumps(filas, indent=0)};\n"
    )
    salida.write_text(texto, encoding="utf-8")
    print(salida)
