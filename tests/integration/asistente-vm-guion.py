#!/usr/bin/env python3
"""Abre el asistente con Súper+Espacio y conversa, dentro de la VM (#182).

Lo lanza tests/integration/conversar-vm.sh por la consola serie como el
usuario del escritorio. Toma el entorno de su sesión gráfica (el de
lxqt-panel), activa el bus de accesibilidad como lo haría un lector de
pantalla y:
  1. pulsa Súper+Espacio con un teclado virtual de Wayland (wtype): labwc
     debe abrir nuxai-asistente; mide el tiempo hasta que su ventana aparece
     en el árbol de accesibilidad;
  2. escribe una pregunta en el campo "Pregunta" y pulsa Intro;
  3. espera la respuesta leyendo el árbol de accesibilidad (lo mismo que lee
     un lector de pantalla): el aviso "Cargando el modelo…" si el motor
     estaba parado y luego el texto de "Asistente: ...";
  4. mide el PSS del proceso y lo cierra con Esc.

Escribe una línea NUXAI-ASISTENTE con el resultado. El texto de la
respuesta no se imprime: solo su longitud.
Uso: asistente-vm-guion.py [--timeout S]
"""

import argparse
import os
import subprocess
import sys
import time

PREGUNTA = "¿Cuál es la capital de Chile? Responde en una frase."


def entorno_de_sesion():
    """Variables de la sesión gráfica del usuario (las de su lxqt-panel)."""
    pid = subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "lxqt-panel"],
                         capture_output=True, text=True, check=False).stdout.split()
    if not pid:
        sys.exit("ASISTENTE-FALLO: no hay sesión gráfica (lxqt-panel)")
    with open(f"/proc/{pid[0]}/environ", "rb") as f:
        for par in f.read().split(b"\0"):
            clave, _, valor = par.decode(errors="replace").partition("=")
            if clave in ("WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS", "XDG_SESSION_TYPE"):
                os.environ[clave] = valor


def nodos(raiz):
    pila = [raiz]
    while pila:
        n = pila.pop()
        if n is None:
            continue
        yield n
        try:
            pila.extend(n[i] for i in range(n.childCount))
        except Exception:  # noqa: BLE001, S110 - un nodo puede desaparecer mientras se recorre
            pass


def app_asistente(pyatspi):
    escritorio = pyatspi.Registry.getDesktop(0)
    for i in range(escritorio.childCount):
        app = escritorio[i]
        if app is not None and app.name == "nuxai-asistente":
            return app
    return None


def pid_asistente():
    p = subprocess.run(["pgrep", "-u", str(os.getuid()), "-x", "nuxai-asistente"],
                       capture_output=True, text=True, check=False).stdout.split()
    return p[0] if p else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--timeout", type=int, default=900)
    args = ap.parse_args()
    entorno_de_sesion()
    # Como un lector de pantalla: Qt expone su árbol si el bus lo pide.
    subprocess.run(["busctl", "--user", "set-property", "org.a11y.Bus", "/org/a11y/bus",
                    "org.a11y.Status", "IsEnabled", "b", "true"], check=True)
    import pyatspi  # tras fijar DBUS_SESSION_BUS_ADDRESS

    if pid_asistente():
        sys.exit("ASISTENTE-FALLO: el asistente ya estaba abierto")
    t0 = time.monotonic()
    subprocess.run(["wtype", "-M", "logo", "-k", "space", "-m", "logo"], check=True)
    app = None
    while time.monotonic() - t0 < 60:
        app = app_asistente(pyatspi)
        if app is not None and any(n.getRoleName() == "frame" for n in nodos(app)):
            break
        app = None
        time.sleep(0.1)
    if app is None:
        print("NUXAI-ASISTENTE atajo=no", flush=True)
        sys.exit("ASISTENTE-FALLO: Súper+Espacio no abrió el asistente en 60 s")
    ventana_ms = int((time.monotonic() - t0) * 1000)

    entrada = next((n for n in nodos(app) if n.name == "Pregunta"), None)
    if entrada is None:
        sys.exit("ASISTENTE-FALLO: no encuentro el campo Pregunta en el árbol de accesibilidad")
    time.sleep(0.5)
    subprocess.run(["wtype", "-s", "300", PREGUNTA], check=True)
    subprocess.run(["wtype", "-k", "Return"], check=True)

    cargando = "no"
    respuesta = ""
    fin = time.monotonic() + args.timeout
    while time.monotonic() < fin:
        textos = [n.name or "" for n in nodos(app)]
        avisos = [n.name or "" for n in nodos(app) if n.getRoleName() in ("alert", "notification")]
        if any(t.startswith("Cargando") for t in avisos):
            cargando = "visto"
        if any(t.startswith(("No se pudo", "No hay un modelo", "El servicio", "Tu cuenta")) for t in avisos):
            print(f"NUXAI-ASISTENTE atajo=ok ventana_ms={ventana_ms} respuesta=error", flush=True)
            sys.exit(f"ASISTENTE-FALLO: el asistente avisa: {[a for a in avisos if a]}")
        pregunta_vista = any(t == "Tú: " + PREGUNTA for t in textos)
        resp = [t[len("Asistente: "):] for t in textos if t.startswith("Asistente: ")]
        if pregunta_vista and resp and resp[-1].strip() and not any(a for a in avisos):
            respuesta = resp[-1]
            break
        time.sleep(0.5)
    if not respuesta:
        sys.exit(f"ASISTENTE-FALLO: sin respuesta en {args.timeout} s")

    pid = pid_asistente()
    pss = 0
    with open(f"/proc/{pid}/smaps_rollup") as f:
        for linea in f:
            if linea.startswith("Pss:"):
                pss = int(linea.split()[1]) // 1024
    subprocess.run(["wtype", "-k", "Escape"], check=True)
    cerrado = "no"
    for _ in range(50):
        if not pid_asistente():
            cerrado = "si"
            break
        time.sleep(0.1)
    print(f"NUXAI-ASISTENTE atajo=ok ventana_ms={ventana_ms} cargando={cargando} respuesta=ok "
          f"caracteres={len(respuesta)} pss_mib={pss} cerrado_con_esc={cerrado}", flush=True)
    if cerrado != "si":
        sys.exit("ASISTENTE-FALLO: Esc no cerró el asistente")


if __name__ == "__main__":
    main()
