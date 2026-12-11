#!/usr/bin/env python3
"""Espejo local anclado a una instantánea de snapshot.ubuntu.com (issue #63).

Sirve en 127.0.0.1 un archivo de Ubuntu para APT/mmdebstrap:
  /dists/...  siempre desde la instantánea (Release firmado e índices: fijan
              QUÉ versión y QUÉ suma SHA-256 tiene cada paquete).
  /pool/...   primero desde un espejo rápido (por ejemplo el de Azure, que
              usan los runners de GitHub) y, si ahí ya no está (404), desde
              la instantánea.

No hace falta confiar en el espejo rápido: APT comprueba la firma del Release
de la instantánea y la suma de cada .deb contra sus índices. Un .deb distinto
del de la instantánea se rechaza. Así la construcción queda anclada a la
instantánea (mismos paquetes hoy y dentro de un año) sin bajar los .deb a la
velocidad de snapshot.ubuntu.com.

Uso: espejo-anclado.py <puerto> <url-instantánea> <url-espejo-rápido> [ca.crt]
Al terminar (SIGTERM) escribe cuántos .deb salieron de cada origen.
"""
import http.server
import posixpath
import shutil
import signal
import ssl
import sys
import threading
import time
import urllib.error
import urllib.request

puerto, instantanea, rapido = int(sys.argv[1]), sys.argv[2].rstrip("/"), sys.argv[3].rstrip("/")
contexto = ssl.create_default_context(cafile=sys.argv[4]) if len(sys.argv) > 4 else None
cuenta = {"rapido": 0, "instantanea": 0, "indices": 0}
candado = threading.Lock()


def abrir(url, intentos):
    """Abre una URL con reintentos ante errores de red o 5xx (no ante 404)."""
    for i in range(intentos):
        try:
            return urllib.request.urlopen(url, timeout=120, context=contexto)
        except urllib.error.HTTPError as e:
            if e.code < 500 or i == intentos - 1:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if i == intentos - 1:
                raise
        time.sleep(2 * (i + 1))
    raise RuntimeError("sin intentos")


class Manejador(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def responder(self, cuerpo):
        ruta = posixpath.normpath(self.path.split("?", 1)[0])
        if ".." in ruta.split("/") or not (ruta.startswith("/dists/") or ruta.startswith("/pool/")):
            self.send_error(403)
            return
        try:
            if ruta.startswith("/dists/"):
                r, origen = abrir(instantanea + ruta, 6), "indices"
            else:
                try:
                    r, origen = abrir(rapido + ruta, 3), "rapido"
                except urllib.error.HTTPError as e:
                    if e.code != 404:
                        raise
                    r, origen = abrir(instantanea + ruta, 6), "instantanea"
        except urllib.error.HTTPError as e:
            self.send_error(e.code)
            return
        except Exception:
            self.send_error(502)
            return
        with r:
            self.send_response(200)
            for cabecera in ("Content-Length", "Content-Type", "Last-Modified"):
                if r.headers.get(cabecera):
                    self.send_header(cabecera, r.headers[cabecera])
            self.end_headers()
            if cuerpo:
                shutil.copyfileobj(r, self.wfile, 1 << 20)
        with candado:
            cuenta[origen] += 1

    def do_GET(self):
        self.responder(True)

    def do_HEAD(self):
        self.responder(False)


def terminar(*_):
    print(f"[espejo-anclado] .deb desde el espejo rápido: {cuenta['rapido']}, "
          f"desde la instantánea: {cuenta['instantanea']}, índices: {cuenta['indices']}", flush=True)
    sys.exit(0)


signal.signal(signal.SIGTERM, terminar)
servidor = http.server.ThreadingHTTPServer(("127.0.0.1", puerto), Manejador)
print(f"[espejo-anclado] 127.0.0.1:{puerto}: índices de {instantanea}, paquetes de {rapido}", flush=True)
servidor.serve_forever()
