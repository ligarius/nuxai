#!/usr/bin/env bash
# Prueba de la semilla cloud-init de la VM de desarrollo (issue #2).
# Genera la semilla con create-dev-vm.sh --solo-semilla y comprueba, en un
# contenedor ubuntu:26.04 con cloud-init, que:
#   1. el esquema de cloud-init la acepta;
#   2. instala todos los paquetes de distro/packages/*.list y sddm;
#   3. escribe cada archivo de distro/*/etc y distro/*/usr/share con el
#      mismo contenido;
#   4. aparta la sesión X11 de LXQt e inicia en graphical.target;
#   5. no instala paquetes recomendados, como la prueba de sesión.
# No necesita KVM. Uso: tests/unit/semilla-cloud-init.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }

tmp="$(mktemp -d)"
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() { rm -rf "$tmp"; }
trap limpiar EXIT

"$raiz/scripts/setup/create-dev-vm.sh" --solo-semilla "$tmp/semilla" >/dev/null
[ -s "$tmp/semilla/user-data" ] || { echo "[semilla] FALLA: no se generó user-data"; exit 1; }

"$motor" run --rm -i -v "$tmp/semilla:/semilla:ro" -v "$raiz:/nuxai:ro" "$imagen" bash -s <<'INTERNO'
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq --no-install-recommends cloud-init python3-yaml >/dev/null 2>&1
f=0
if cloud-init schema -c /semilla/user-data >/tmp/esquema.log 2>&1; then
  echo "[semilla] OK: esquema de cloud-init válido"
else
  cat /tmp/esquema.log; echo "[semilla] FALLA: esquema no válido"; f=1
fi
python3 - <<'PY' || f=1
import base64, glob, os, re, sys, yaml
d = yaml.safe_load(open("/semilla/user-data"))
fallos = 0
def falla(m):
    global fallos
    print("[semilla] FALLA:", m); fallos += 1
paquetes = set(d.get("packages", []))
for lista in glob.glob("/nuxai/distro/packages/*.list"):
    for linea in open(lista):
        p = re.sub(r"#.*", "", linea).strip()
        if p and p not in paquetes:
            falla(f"falta el paquete {p} de {os.path.basename(lista)}")
if "sddm" not in paquetes:
    falla("falta sddm")
escritos = {w["path"]: w for w in d.get("write_files", [])}
for prefijo in ("etc", "usr/share"):
  for dir_etc in glob.glob("/nuxai/distro/*/" + prefijo):
    for base, _, archivos in os.walk(dir_etc):
        for a in archivos:
            origen = os.path.join(base, a)
            destino = f"/{prefijo}/" + os.path.relpath(origen, dir_etc)
            w = escritos.get(destino)
            if w is None:
                falla(f"no escribe {destino}"); continue
            if base64.b64decode(w["content"]) != open(origen, "rb").read():
                falla(f"contenido distinto en {destino}")
            if w.get("permissions") != "0644" or w.get("owner") != "root:root":
                falla(f"permisos u dueño incorrectos en {destino}")
cmds = [" ".join(c) if isinstance(c, list) else c for c in d.get("runcmd", [])]
if not any("dpkg-divert" in c and "/usr/share/xsessions/lxqt.desktop" in c for c in cmds):
    falla("no aparta la sesión X11 de LXQt")
if not any("set-default graphical.target" in c for c in cmds):
    falla("no fija graphical.target")
if 'APT::Install-Recommends "false"' not in d.get("apt", {}).get("conf", ""):
    falla("instala paquetes recomendados (las listas no los incluyen)")
for w in escritos.values():
    if w["path"].startswith("/etc/sudoers.d/") and "NOPASSWD: ALL" in w.get("content", ""):
        falla(f"{w['path']} da sudo sin contraseña para todo")
if d.get("ssh_pwauth") is not False:
    falla("SSH con contraseña no está desactivado")
if fallos == 0:
    print(f"[semilla] OK: {len(paquetes)} paquetes y {len(escritos)} archivos coinciden con distro/")
sys.exit(1 if fallos else 0)
PY
exit "$f"
INTERNO
echo "[semilla] todas las comprobaciones pasaron"
