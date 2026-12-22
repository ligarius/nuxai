#!/usr/bin/env python3
"""Ventana mínima con WebKitGTK 4.1 (el motor web de Tauri 2 en Linux).

Abre una ventana GTK 3 con un WebView que carga una página HTML local de una
sola línea y se queda abierta hasta que la maten. La usa
tests/performance/webkit-pss.sh para medir el PSS de WebKitGTK (P11).
Sin red: la página se carga con load_html y no pide recursos.
"""

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gtk, WebKit2  # noqa: E402

PAGINA = "<!doctype html><html><body><h1>Nuxai</h1><p>WebKitGTK en reposo.</p></body></html>"


def main():
    ventana = Gtk.Window(title="nuxai-webkit-pss")
    ventana.set_default_size(800, 600)
    vista = WebKit2.WebView()
    vista.load_html(PAGINA, "about:blank")
    ventana.add(vista)
    ventana.connect("destroy", Gtk.main_quit)
    ventana.show_all()
    Gtk.main()


if __name__ == "__main__":
    main()
