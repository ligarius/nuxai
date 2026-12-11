#!/usr/bin/env bash
# Prueba de vuelta atrás en QEMU (issue #54, ADR 0007).
#
# Parte de un disco ya instalado por tests/installation/instalar-iso-qemu.sh
# (no lo modifica: trabaja sobre una capa qcow2 encima) y comprueba que:
#
#   1. el sistema arranca hasta la pantalla de inicio (SDDM activo);
#   2. instalar con APT un paquete que rompe SDDM deja snapshots de snapper
#      antes y después, y tras reiniciar SDDM ya no arranca;
#   3. `nuxai-rollback` vuelve al snapshot anterior a la actualización y,
#      tras reiniciar, SDDM arranca de nuevo y el archivo roto no está.
#
# Uso: tests/installation/rollback-test.sh [bios|sb]   (por defecto bios)
# Requisitos: haber corrido antes instalar-iso-qemu.sh con el mismo modo.
# Registro: out/rollback-<modo>.log (consola serie de los tres arranques).
set -euo pipefail

cd "$(dirname "$0")/../.."
modo="${1:-bios}"
case "$modo" in bios | sb) ;; *)
  echo "Uso: $0 [bios|sb]" >&2
  exit 2
  ;;
esac

base="out/instalar-$modo"
if [ ! -f "$base/disco.qcow2" ] || [ ! -f "$base/instalar.conf" ]; then
  echo "Falta un disco instalado: corre antes tests/installation/instalar-iso-qemu.sh $modo" >&2
  exit 1
fi
for b in qemu-system-x86_64 qemu-img python3 dpkg-deb; do
  command -v "$b" >/dev/null || { echo "Falta $b" >&2; exit 1; }
done

trabajo="out/rollback-$modo"
rm -rf "$trabajo"
mkdir -p "$trabajo"
chmod 0700 "$trabajo"
disco="$trabajo/disco.qcow2"
qemu-img create -q -f qcow2 -b "$(realpath "$base/disco.qcow2")" -F qcow2 "$disco"
log="out/rollback-$modo.log"
: >"$log"

# Paquete roto de prueba: un drop-in que hace fallar a SDDM.
deb_dir="$trabajo/nuxai-prueba-roto"
mkdir -p "$deb_dir/DEBIAN" "$deb_dir/etc/systemd/system/sddm.service.d"
cat >"$deb_dir/DEBIAN/control" <<'CONTROL'
Package: nuxai-prueba-roto
Version: 1.0
Architecture: all
Maintainer: Nuxai <nuxai@example.invalid>
Description: Paquete de prueba que rompe SDDM (solo para tests de rollback)
CONTROL
cat >"$deb_dir/etc/systemd/system/sddm.service.d/romper.conf" <<'ROTO'
[Service]
ExecStart=
ExecStart=/bin/false
ROTO
dpkg-deb --root-owner-group -b "$deb_dir" "$trabajo/roto.deb" >/dev/null

maquina=q35
firmware=()
tpm=()
if [ "$modo" = sb ]; then
  maquina=q35,smm=on
  cp "$base/vars.fd" "$trabajo/vars.fd"
  cp -a "$base/tpm" "$trabajo/tpm"
  firmware=(-global "driver=cfi.pflash01,property=secure,value=on"
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd"
    -drive "if=pflash,format=raw,unit=1,file=$trabajo/vars.fd")
  tpm=(-chardev "socket,id=chrtpm,path=$trabajo/tpm/sock"
    -tpmdev "emulator,id=tpm0,chardev=chrtpm" -device "tpm-tis,tpmdev=tpm0")
fi
acel=()
if [ -w /dev/kvm ]; then acel=(-enable-kvm -cpu host); else echo "Aviso: sin KVM, será lento." >&2; fi

qpid=""
terminar() {
  if [ -n "$qpid" ]; then kill "$qpid" 2>/dev/null || true; fi
  if [ -f "$trabajo/tpm/pid" ]; then kill "$(cat "$trabajo/tpm/pid")" 2>/dev/null || true; fi
}
trap terminar EXIT

if [ "$modo" = sb ]; then
  rm -f "$trabajo/tpm/sock" "$trabajo/tpm/pid"
  swtpm socket --tpm2 --tpmstate "dir=$trabajo/tpm" \
    --ctrl "type=unixio,path=$trabajo/tpm/sock" --daemon --pid "file=$trabajo/tpm/pid"
fi

# Una sola VM: los reinicios se hacen dentro (sin -no-reboot), así el TPM sigue conectado.
qemu-system-x86_64 -machine "$maquina" "${acel[@]}" "${firmware[@]}" "${tpm[@]}" \
  -m "${NUXAI_RAM_MB:-4096}" -smp "${NUXAI_CPUS:-2}" \
  -drive "file=$disco,if=virtio,format=qcow2" -boot c \
  -display none \
  -chardev "socket,id=s0,path=$trabajo/serie.sock,server=on,wait=off,logfile=$log" \
  -serial chardev:s0 \
  -nic user,model=virtio-net-pci &
qpid=$!
sleep 2

# El guion habla con la VM por la consola serie: frase LUKS, inicio de sesión
# en la consola y órdenes. Las claves salen de la configuración de la instalación.
NUXAI_CONF="$base/instalar.conf" NUXAI_DEB="$trabajo/roto.deb" \
  python3 - "$trabajo/serie.sock" "${NUXAI_TIMEOUT:-1800}" <<'PY'
import base64, os, re, socket, sys, time

ruta, limite = sys.argv[1], int(sys.argv[2])
conf = dict(l.split("=", 1) for l in open(os.environ["NUXAI_CONF"]).read().splitlines() if "=" in l)
frase, usuario, clave = conf["FRASE_LUKS"], conf["USUARIO"], conf["CLAVE"]
deb = base64.b64encode(open(os.environ["NUXAI_DEB"], "rb").read()).decode()

s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
for _ in range(30):
    try:
        s.connect(ruta)
        break
    except OSError:
        time.sleep(1)
s.settimeout(0.5)
bufer = ""

def leer():
    global bufer
    try:
        while True:
            d = s.recv(65536)
            if not d:
                break
            bufer += d.decode(errors="replace")
    except OSError:
        pass

def esperar(patron, t=limite):
    """Espera un texto en lo recibido desde la última marca y lo consume."""
    global bufer
    fin = time.time() + t
    while time.time() < fin:
        leer()
        m = re.search(patron, bufer)
        if m:
            bufer = bufer[m.end():]
            return m
        time.sleep(0.5)
    print(f"FALLO: no apareció {patron!r} en {t}s", file=sys.stderr)
    sys.exit(1)

def enviar(texto):
    s.sendall(texto.encode() + b"\r")

n = 0
def orden(cmd, t=600):
    """Ejecuta una orden en la consola y devuelve su salida y su código."""
    global n
    n += 1
    fin = f"FIN-{n}-"
    enviar(f"{cmd}; echo {fin}$?")
    m = esperar(re.escape(fin) + r"(\d+)", t)
    return int(m.group(1))

def arrancar_y_entrar(etapa):
    esperar(r"Please unlock disk")
    time.sleep(2)
    enviar(frase)
    esperar(r"login:")
    time.sleep(3)
    enviar(usuario)
    esperar(r"[Pp]assword:", 60)
    enviar(clave)
    esperar(r"\$ ", 120)
    enviar("export PS1='$ '")
    print(f"[{etapa}] sesión de consola abierta")

def sddm_activo(t=600):
    # SDDM puede tardar en arrancar con TCG: se espera a que deje de "activating".
    enviar(f"for i in $(seq 1 {t // 5}); do s=$(systemctl is-active sddm); "
           f"[ \"$s\" = activating ] || break; sleep 5; done; echo ESTADO-SDDM=$s")
    return esperar(r"ESTADO-SDDM=(\w+)", t + 60).group(1)

def sudo(cmd, t=600):
    return orden(f"echo '{clave}' | sudo -S -p '' sh -c '{cmd}'", t)

# 1. Estado inicial.
arrancar_y_entrar("inicio")
estado = sddm_activo()
print(f"[inicio] sddm: {estado}")
if estado != "active":
    print("FALLO: el sistema instalado no llega a la pantalla de inicio", file=sys.stderr)
    sys.exit(1)

# 2. Actualización rota por APT (snapper toma snapshots antes y después).
enviar(f"echo {deb} | base64 -d > /tmp/roto.deb")
time.sleep(2)
if sudo("apt-get install -y /tmp/roto.deb >/tmp/apt.log 2>&1") != 0:
    print("FALLO: no se pudo instalar el paquete de prueba", file=sys.stderr)
    sys.exit(1)
sudo("snapper -c root list")
enviar("echo '" + clave + "' | sudo -S -p '' snapper -c root list --columns number,type,description | grep -c apt; echo CUENTA-APT")
m = esperar(r"(\d+)\s+CUENTA-APT", 60)
if int(m.group(1)) < 2:
    print("FALLO: APT no dejó los snapshots pre y post de snapper", file=sys.stderr)
    sys.exit(1)
print("[roto] snapper tomó snapshots antes y después de APT")
enviar("echo '" + clave + "' | sudo -S -p '' systemctl reboot")

arrancar_y_entrar("roto")
estado = sddm_activo(120)
print(f"[roto] sddm: {estado}")
if estado == "active":
    print("FALLO: el paquete de prueba no rompió SDDM; la prueba no sirve", file=sys.stderr)
    sys.exit(1)

# 3. Vuelta atrás al snapshot anterior a la actualización.
if sudo("nuxai-rollback --si", 600) != 0:
    print("FALLO: nuxai-rollback falló o no existe", file=sys.stderr)
    sys.exit(1)
enviar("echo '" + clave + "' | sudo -S -p '' systemctl reboot")

arrancar_y_entrar("recuperado")
estado = sddm_activo()
print(f"[recuperado] sddm: {estado}")
if estado != "active":
    print("FALLO: tras volver atrás el sistema no llega a la pantalla de inicio", file=sys.stderr)
    sys.exit(1)
if orden("test ! -e /etc/systemd/system/sddm.service.d/romper.conf") != 0:
    print("FALLO: el archivo del paquete roto sigue ahí", file=sys.stderr)
    sys.exit(1)
print("OK: actualización rota deshecha; el sistema vuelve a la pantalla de inicio")
PY
