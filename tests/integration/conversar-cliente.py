#!/usr/bin/env python3
"""Conversa con el modelo local por el AI Gateway, como lo haría una app de la
sesión (#125). Corre DENTRO de Nuxai instalado, con un usuario del grupo nuxai.
Solo usa la biblioteca estándar.

Hace una petición en streaming y otra completa, mide el tiempo hasta el primer
fragmento de texto y el total, y escribe una línea:

  NUXAI-CONVERSAR stream=ok completa=ok primer_token_s=.. stream_s=.. completa_s=.. caracteres=..

Sale con 1 si alguna respuesta falla o llega vacía.
Uso: conversar-cliente.py [--modelo ID] [--timeout SEGUNDOS] [--socket RUTA] [--token-file RUTA]
"""

from __future__ import annotations

import argparse
import http.client
import json
import socket
import sys
import time

SOCKET = "/run/nuxai/ai-core/gateway.sock"
TOKEN = "/run/nuxai/ai-core/token"
PREGUNTA = "¿Cuál es la capital de Chile? Responde en una frase corta."


class ConexionUnix(http.client.HTTPConnection):
    def __init__(self, ruta: str, timeout: float) -> None:
        super().__init__("localhost", timeout=timeout)
        self.ruta = ruta

    def connect(self) -> None:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.settimeout(self.timeout)
        s.connect(self.ruta)
        self.sock = s


def pedir(ruta: str, modelo: str, token: str, stream: bool, timeout: float) -> tuple[str, float, float]:
    """Devuelve (texto, segundos hasta el primer texto, segundos totales)."""
    cuerpo = json.dumps(
        {
            "model": modelo,
            "stream": stream,
            "max_tokens": 48,
            "messages": [{"role": "user", "content": PREGUNTA}],
        }
    )
    c = ConexionUnix(ruta, timeout)
    t0 = time.monotonic()
    c.request(
        "POST",
        "/v1/chat/completions",
        body=cuerpo.encode(),
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    r = c.getresponse()
    if r.status != 200:
        raise RuntimeError(f"HTTP {r.status}: {r.read(300).decode(errors='replace')}")
    if not stream:
        datos = json.loads(r.read())
        t = time.monotonic() - t0
        return datos["choices"][0]["message"]["content"], t, t
    texto, primero = "", None
    for linea in r:
        linea = linea.strip()
        if not linea.startswith(b"data: "):
            continue
        dato = linea[len(b"data: ") :]
        if dato == b"[DONE]":
            break
        trozo = json.loads(dato)
        if "error" in trozo:
            raise RuntimeError(f"error en el stream: {trozo['error']}")
        parte = trozo["choices"][0]["delta"].get("content") or ""
        if parte and primero is None:
            primero = time.monotonic() - t0
        texto += parte
    total = time.monotonic() - t0
    return texto, primero if primero is not None else total, total


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--modelo", default="qwen3.5-2b")
    p.add_argument("--timeout", type=float, default=600)
    p.add_argument("--socket", default=SOCKET)
    p.add_argument("--token-file", default=TOKEN)
    a = p.parse_args()
    with open(a.token_file, encoding="ascii") as f:
        token = f.read().strip()
    campos = {}
    estado = 0
    for nombre, stream in (("stream", True), ("completa", False)):
        try:
            texto, primero, total = pedir(a.socket, a.modelo, token, stream, a.timeout)
        except (OSError, RuntimeError, ValueError, KeyError) as e:
            print(f"[conversar] {nombre}: {e}", file=sys.stderr)
            campos[nombre] = "falla"
            estado = 1
            continue
        campos[nombre] = "ok" if texto.strip() else "vacia"
        if not texto.strip():
            estado = 1
        if stream:
            campos["primer_token_s"] = f"{primero:.1f}"
            campos["stream_s"] = f"{total:.1f}"
            campos["caracteres"] = str(len(texto))
        else:
            campos["completa_s"] = f"{total:.1f}"
        # Una línea de la respuesta, para el registro de la prueba.
        print(f"[conversar] {nombre}: {texto.strip().splitlines()[0][:120] if texto.strip() else '(vacía)'}")
    print("NUXAI-CONVERSAR " + " ".join(f"{k}={v}" for k, v in campos.items()), flush=True)
    return estado


if __name__ == "__main__":
    sys.exit(main())
