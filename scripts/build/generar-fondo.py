#!/usr/bin/env python3
"""Genera las imágenes de marca "Noche" de Nuxai (Sprint 2, mockup A).

Dibuja con Pillow a 2x y reduce para suavizar bordes. Salidas en
distro/branding/usr/share/nuxai/:
  fondos/noche.png  fondo de escritorio, bloqueo y pantalla de inicio (2560x1440)
  logo.png          marca "N" en turquesa (256x256), para la pantalla de inicio

El logo del menú del panel es logo.svg (a mano, mismo trazo).

Uso: python3 scripts/build/generar-fondo.py [carpeta-destino]
Requiere: Pillow (python3-pil en Ubuntu).
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ANCHO, ALTO = 2560, 1440
ESCALA = 2  # supermuestreo
FONDO = "#0B1220"
ACENTO = (0x2D, 0xD4, 0xBF)


def cubica(p0, p1, p2, p3, pasos=64):
    """Puntos de una curva de Bézier cúbica."""
    puntos = []
    for i in range(pasos + 1):
        t = i / pasos
        u = 1 - t
        x = u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0]
        y = u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1]
        puntos.append((x, y))
    return puntos


def dibujar(salida: Path) -> None:
    w, h = ANCHO * ESCALA, ALTO * ESCALA
    # Coordenadas del mockup (1280x800) llevadas al tamaño final.
    sx, sy = w / 1280, h / 800
    s = min(sx, sy)
    img = Image.new("RGB", (w, h), FONDO)
    d = ImageDraw.Draw(img, "RGBA")
    cx, cy = 1010 * sx, 250 * sy

    def circulo(r, **kw):
        r *= s
        d.ellipse((cx - r, cy - r, cx + r, cy + r), **kw)

    circulo(300, outline="#1E3A4A", width=int(2 * s))
    circulo(210, outline="#1F4D57", width=int(2 * s))
    circulo(120, fill="#12303A")
    circulo(56, fill=ACENTO + (int(255 * 0.85),))

    # Ola inferior: M0 640 C260 560 520 700 820 600 S1180 560 1280 610 V800 H0 Z
    tramo1 = cubica((0, 640), (260, 560), (520, 700), (820, 600))
    reflejo = (2 * 820 - 520, 2 * 600 - 700)
    tramo2 = cubica((820, 600), reflejo, (1180, 560), (1280, 610))
    ola = [(x * sx, y * sy) for x, y in tramo1 + tramo2[1:]]
    ola += [(1280 * sx, 800 * sy), (0, 800 * sy)]
    d.polygon(ola, fill="#0F1A2B")

    img = img.resize((ANCHO, ALTO), Image.LANCZOS)
    salida.parent.mkdir(parents=True, exist_ok=True)
    img.save(salida, optimize=True)


def logo(salida: Path, lado: int = 256) -> None:
    """La "N" de Nuxai: M5 19 V5 L19 19 V5 en una caja de 24, trazo redondo."""
    w = lado * ESCALA
    img = Image.new("RGBA", (w, w), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = w / 24
    grosor = 2.6 * k
    puntos = [(5 * k, 19 * k), (5 * k, 5 * k), (19 * k, 19 * k), (19 * k, 5 * k)]
    d.line(puntos, fill=ACENTO + (255,), width=round(grosor), joint="curve")
    r = grosor / 2
    for x, y in (puntos[0], puntos[-1]):
        d.ellipse((x - r, y - r, x + r, y + r), fill=ACENTO + (255,))
    img = img.resize((lado, lado), Image.LANCZOS)
    img.save(salida, optimize=True)


if __name__ == "__main__":
    raiz = Path(__file__).resolve().parents[2]
    destino = Path(sys.argv[1]) if len(sys.argv) > 1 else raiz / "distro/branding/usr/share/nuxai"
    dibujar(destino / "fondos/noche.png")
    logo(destino / "logo.png")
    print(destino)
