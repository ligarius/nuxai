#!/usr/bin/env bash
# Prueba de la configuración de Calamares de Nuxai (issue #93).
# En un contenedor ubuntu:26.04 con el paquete calamares comprueba que:
#   1. cada .conf es YAML válido y cumple el esquema *.schema.yaml que trae el
#      paquete para ese módulo (los que lo traen);
#   2. cada módulo de la secuencia existe en el paquete y cada instancia tiene
#      su archivo de configuración;
#   3. el disco sigue el ADR 0007 igual que nuxai-instalar: LUKS2 marcado por
#      defecto, /boot ext4 sin cifrar, btrfs con @, @home, @snapshots, @var_log;
#      sin particionado manual y sin aceptar usuarios que ya existen;
#   4. local-first: sin geoip, sin comprobación de internet, sin uploadServer;
#   5. Calamares carga la configuración y la marca sin errores (pantalla
#      virtual offscreen, 40 s);
#   6. calamares-desatendido maneja Calamares por accesibilidad;
#   7. el lanzador "Instalar Nuxai" (nuxai-instalar-grafico) abre Calamares
#      como lo haría la persona en la sesión live: desde su usuario, en su
#      sesión Wayland y con el sudo de la imagen (sudo-rs, que ignora -E).
# Uso: tests/unit/calamares-config.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Error: hace falta podman o docker." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends calamares python3-yaml python3-jsonschema \
    labwc qt6-wayland python3-pyatspi at-spi2-core dbus-bin dbus-daemon wtype sudo-rs >/dev/null
  cp -a /repo/distro/installer/calamares/. /etc/calamares/
  cp -a /repo/distro/branding/usr/share/nuxai /usr/share/
  python3 - <<PY
import glob, os, sys, yaml, jsonschema

fallas = []
def ok(m): print("[calamares] OK:", m)
def falla(m): print("[calamares] FALLA:", m); fallas.append(m)

moddir = "/usr/lib/x86_64-linux-gnu/calamares/modules"
confs = {}
for ruta in sorted(glob.glob("/etc/calamares/modules/*.conf")):
    try:
        confs[os.path.basename(ruta)[:-5]] = yaml.safe_load(open(ruta)) or {}
    except yaml.YAMLError as e:
        falla(f"{ruta} no es YAML válido: {e}")
settings = yaml.safe_load(open("/etc/calamares/settings.conf"))
marca = yaml.safe_load(open("/etc/calamares/branding/nuxai/branding.desc"))
ok(f"{len(confs)} archivos de módulo y settings.conf son YAML válido")

# 1. Esquemas del paquete.
instancias = {i["id"]: i for i in settings.get("instances", [])}
validados = 0
for nombre, conf in confs.items():
    modulo = nombre
    for i in instancias.values():
        if i["config"] == nombre + ".conf":
            modulo = i["module"]
    esquema = os.path.join(moddir, modulo, modulo + ".schema.yaml")
    if os.path.exists(esquema):
        try:
            jsonschema.validate(conf, yaml.safe_load(open(esquema)))
            validados += 1
        except jsonschema.ValidationError as e:
            falla(f"{nombre}.conf no cumple {esquema}: {e.message}")
ok(f"{validados} configuraciones validadas contra el esquema del paquete")

# 2. Módulos de la secuencia.
for paso in settings["sequence"]:
    for item in list(paso.values())[0]:
        modulo, _, inst = item.partition("@")
        if not os.path.isdir(os.path.join(moddir, modulo)):
            falla(f"el módulo {modulo} no está en el paquete")
        if inst:
            if inst not in instancias:
                falla(f"falta la instancia {inst} en settings.conf")
            elif not os.path.exists("/etc/calamares/modules/" + instancias[inst]["config"]):
                falla("falta " + instancias[inst]["config"])
ok("los módulos de la secuencia existen en el paquete")

# 3. Disco según el ADR 0007.
p = confs["partition"]
assert p.get("luksGeneration") == "luks2", p.get("luksGeneration")
assert p.get("preCheckEncryption") is True and p.get("enableLuksAutomatedPartitioning") is True
boot = [x for x in p["partitionLayout"] if x.get("mountPoint") == "/boot"]
assert boot and boot[0]["filesystem"] == "ext4" and boot[0].get("noEncrypt") is True, boot
assert p.get("defaultFileSystemType") == "btrfs"
sv = {(x["mountPoint"], x["subvolume"]) for x in confs["mount"]["btrfsSubvolumes"]}
esperado = {("/", "/@"), ("/home", "/@home"), ("/.snapshots", "/@snapshots"), ("/var/log", "/@var_log")}
assert sv == esperado, sv
instalar = open("/repo/distro/installer/nuxai-instalar").read()
for nombre in ("@home", "@snapshots", "@var_log"):
    assert nombre in instalar, nombre
ok("disco: LUKS2 marcado por defecto, /boot ext4 sin cifrar, btrfs con los mismos subvolúmenes que nuxai-instalar")
# Sin particionado manual: allí no se aplica partitionLayout y la instalación
# fallaría en nuxai-post-instalar después de tocar el disco (sin /boot aparte
# o con raíz no btrfs). Borrar, reemplazar y "junto a" sí usan el layout.
if p.get("allowManualPartitioning") is not False:
    falla("partition.conf permite particionado manual (sin /boot ni btrfs garantizados)")
else:
    ok("sin particionado manual: siempre se usa el layout con /boot y btrfs")

# Nombres de usuario que ya existen en la imagen: Calamares crearía un usuario
# y un grupo con ese nombre y fallaría después de copiar el sistema.
prohibidos = set(confs["users"]["user"]["forbidden_names"])
existentes = set()
for linea in open("/repo/integrations/systemd/nuxai-sysusers.conf"):
    campos = linea.split()
    if len(campos) >= 2 and campos[0] in ("u", "g", "u!") and not campos[0].startswith("#"):
        existentes.add(campos[1])
faltan = sorted(existentes - prohibidos)
if faltan:
    falla("users.conf acepta nombres que ya existen en la imagen: " + ", ".join(faltan))
else:
    ok(f"users.conf rechaza los {len(existentes)} usuarios y grupos de nuxai-sysusers.conf")

# 4. Local-first.
w = confs["welcome"]
assert "internet" not in w["requirements"]["check"], w["requirements"]["check"]
assert "geoip" not in w and "geoip" not in confs["locale"], "geoip configurado"
assert "uploadServer" not in marca
ok("sin geoip, sin comprobación de internet y sin uploadServer")
for clave in ("productLogo", "productIcon", "productWelcome"):
    assert os.path.exists(marca["images"][clave]), marca["images"][clave]
for img in marca["slideshow"]:
    assert os.path.exists(img), img
ok("las imágenes de la marca existen")
sys.exit(1 if fallas else 0)
PY

  # 5. Calamares carga todo (sin instalar nada: se corta a los 40 s).
  export QT_QPA_PLATFORM=offscreen XDG_RUNTIME_DIR=/tmp/xdg
  mkdir -p -m 0700 "$XDG_RUNTIME_DIR"
  timeout 40 calamares -d >/tmp/calamares.log 2>&1 || true
  if grep -qiE "bail|does not exist|could not load|Bad config|failed to load|module.*not found" /tmp/calamares.log; then
    echo "[calamares] FALLA: Calamares no cargó la configuración:"
    grep -iE "bail|does not exist|could not load|Bad config|failed to load|module.*not found" /tmp/calamares.log | head -20
    exit 1
  fi
  for linea in "Loaded branding component \"nuxai\"" "STARTUP: loadModules for all modules done"; do
    if ! grep -qF "$linea" /tmp/calamares.log; then
      echo "[calamares] FALLA: falta en el registro: $linea"; tail -30 /tmp/calamares.log; exit 1
    fi
  done
  if grep -q "No config file for" /tmp/calamares.log; then
    echo "[calamares] FALLA: módulos sin configuración propia:"; grep -A1 "No config file for" /tmp/calamares.log; exit 1
  fi
  echo "[calamares] OK: Calamares carga la configuración y la marca"

  # 6. calamares-desatendido (prueba de la VM, issue #93): sin un campo
  # obligatorio no arranca nada; con la configuración completa abre Calamares
  # por accesibilidad y, como el contenedor no tiene disco, se para en la
  # bienvenida diciendo que no se cumplen los requisitos.
  conductor=/repo/distro/installer/calamares-desatendido
  printf "USUARIO=prueba\nCLAVE=clave-de-prueba\n" >/tmp/incompleta.conf
  if salida="$("$conductor" /tmp/incompleta.conf 2>&1)"; then
    echo "[calamares] FALLA: el conductor aceptó una configuración sin FRASE_LUKS"; exit 1
  fi
  grep -q "falta FRASE_LUKS" <<<"$salida" || { echo "[calamares] FALLA: $salida"; exit 1; }
  printf "USUARIO=prueba\nCLAVE=clave-de-prueba\nFRASE_LUKS=frase-de-prueba\n" >/tmp/c.conf
  if NUXAI_CALAMARES_PAGINA=60 "$conductor" /tmp/c.conf >/tmp/conductor.log 2>&1; then
    echo "[calamares] FALLA: el conductor terminó bien sin disco"; exit 1
  fi
  for linea in "Calamares abierto" "ERROR: el equipo no cumple los requisitos de Calamares" "[button] '"'"'Next'"'"'"; do
    if ! grep -qF "$linea" /tmp/conductor.log; then
      echo "[calamares] FALLA: falta en la salida del conductor: $linea"; tail -40 /tmp/conductor.log; exit 1
    fi
  done
  echo "[calamares] OK: calamares-desatendido maneja Calamares por accesibilidad"

  # 7. Lanzador de la sesión live: la persona (sin root) pulsa "Instalar Nuxai"
  # dentro de su sesión labwc. La imagen trae sudo-rs, que ignora -E; si el
  # entorno de Wayland no llega a Calamares, Qt cae a xcb y aborta.
  sudo --version | head -1 | grep -q "^sudo-rs" || { echo "[calamares] FALLA: sudo no es sudo-rs"; exit 1; }
  useradd -m persona
  echo "persona ALL=(ALL) NOPASSWD: ALL" >/etc/sudoers.d/persona
  install -d -m 0700 -o persona -g persona /run/user/persona
  chmod 1777 /tmp/.X11-unix 2>/dev/null || true  # lo dejó el labwc de root del paso 6
  runuser -u persona -- env XDG_RUNTIME_DIR=/run/user/persona WLR_BACKENDS=headless \
    WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 labwc >/tmp/labwc-persona.log 2>&1 &
  for _ in $(seq 50); do [ -S /run/user/persona/wayland-0 ] && break; sleep 0.2; done
  [ -S /run/user/persona/wayland-0 ] || { echo "[calamares] FALLA: labwc de la persona no arrancó"; cat /tmp/labwc-persona.log; exit 1; }
  lanzador="$(sed -n "s/^Exec=//p" /repo/distro/installer/nuxai-instalar.desktop)"
  [ "$lanzador" = /usr/lib/nuxai/nuxai-instalar-grafico ] || { echo "[calamares] FALLA: Exec inesperado: $lanzador"; exit 1; }
  estado=0
  runuser -u persona -- env -i PATH=/usr/bin:/bin HOME=/home/persona XDG_RUNTIME_DIR=/run/user/persona \
    WAYLAND_DISPLAY=wayland-0 timeout 40 /repo/distro/installer/nuxai-instalar-grafico -d \
    >/tmp/lanzador.log 2>&1 || estado=$?
  if [ "$estado" != 124 ] || grep -qiE "platform plugin|qt.qpa.xcb|Aborted" /tmp/lanzador.log \
      || ! grep -qF "STARTUP: loadModules for all modules done" /tmp/lanzador.log; then
    echo "[calamares] FALLA: el lanzador no abrió Calamares en la sesión de la persona (salida $estado):"
    grep -iE "ignored|platform|xcb|Aborted|FATAL" /tmp/lanzador.log | head -10; tail -5 /tmp/lanzador.log; exit 1
  fi
  echo "[calamares] OK: \"Instalar Nuxai\" abre Calamares en la sesión Wayland de la persona con sudo-rs"
  echo "[calamares] todo correcto"
'
