#!/usr/bin/env bash
# RAM en reposo del sistema instalado en una VM de 4 GB (issue #61, ADR 0018)
# y, con --presion, prueba de presión de memoria sin swap y con el zram que
# trae el sistema (systemd-zram-generator).
#
# Parte de un disco instalado por tests/installation/instalar-iso-qemu.sh (no
# lo modifica: trabaja sobre una capa qcow2 encima). Activa el inicio de sesión
# automático en SDDM (solo en la capa de prueba) y por cada arranque:
#   frase LUKS y sesión de consola por la serie -> espera labwc y lxqt-panel
#   -> reposo -> tests/performance/ram-reposo.sh.
#
# Con --oom, además, comprueba que un proceso desbocado en nuxai.slice muere
# y el escritorio sigue vivo (tests/integration/oom-escritorio.sh, #64).
#
# Uso: tests/performance/ram-vm.sh [--presion] [--oom] [bios|sb]
# Variables: NUXAI_CORRIDAS (5), NUXAI_REPOSO (120 s), NUXAI_RAM_MB (4096),
#   NUXAI_CPUS (2), NUXAI_TIMEOUT (1800 s por espera).
# Resultado: out/ram-vm/resultado.txt con una línea NUXAI-RAM por corrida, la
#   mediana y el máximo (NUXAI-RAM-MEDIANA, NUXAI-RAM-MAXIMO) y, con
#   --presion, las líneas NUXAI-PRESION (sin swap y con zram, por tipo de datos);
#   con --oom, la línea NUXAI-OOM.
set -euo pipefail

cd "$(dirname "$0")/../.."
presion=0
oom=0
while [ $# -gt 0 ]; do
  case "$1" in
    --presion) presion=1; shift ;;
    --oom) oom=1; shift ;;
    *) break ;;
  esac
done
modo="${1:-bios}"
case "$modo" in bios | sb) ;; *)
  echo "Uso: $0 [--presion] [--oom] [bios|sb]" >&2
  exit 2
  ;;
esac
base="out/instalar-$modo"
if [ ! -f "$base/disco.qcow2" ] || [ ! -f "$base/instalar.conf" ]; then
  echo "Falta un disco instalado: corre antes tests/installation/instalar-iso-qemu.sh $modo" >&2
  exit 1
fi
for b in qemu-system-x86_64 qemu-img python3; do
  command -v "$b" >/dev/null || { echo "Falta $b" >&2; exit 1; }
done

trabajo="out/ram-vm"
rm -rf "$trabajo"
mkdir -p "$trabajo"
chmod 0700 "$trabajo"
disco="$trabajo/disco.qcow2"
qemu-img create -q -f qcow2 -b "$(realpath "$base/disco.qcow2")" -F qcow2 "$disco"
log="$trabajo/serie.log"
: >"$log"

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
# Pantalla virtual (VGA estándar) para que labwc tenga una salida DRM, como en un equipo real.
qemu-system-x86_64 -machine "$maquina" "${acel[@]}" "${firmware[@]}" "${tpm[@]}" \
  -m "${NUXAI_RAM_MB:-4096}" -smp "${NUXAI_CPUS:-2}" \
  -drive "file=$disco,if=virtio,format=qcow2" -boot c \
  -vga std -display none \
  -chardev "socket,id=s0,path=$trabajo/serie.sock,server=on,wait=off,logfile=$log" \
  -serial chardev:s0 \
  -nic user,model=virtio-net-pci &
qpid=$!
sleep 2

NUXAI_CONF="$base/instalar.conf" NUXAI_PRESION="$presion" NUXAI_OOM="$oom" \
  NUXAI_CORRIDAS="${NUXAI_CORRIDAS:-5}" NUXAI_REPOSO="${NUXAI_REPOSO:-120}" \
  python3 - "$trabajo/serie.sock" "${NUXAI_TIMEOUT:-1800}" "$trabajo/resultado.txt" <<'PY'
import base64, os, re, socket, statistics, sys, time

ruta, limite, salida = sys.argv[1], int(sys.argv[2]), sys.argv[3]
conf = dict(l.split("=", 1) for l in open(os.environ["NUXAI_CONF"]).read().splitlines() if "=" in l)
frase, usuario, clave = conf["FRASE_LUKS"], conf["USUARIO"], conf["CLAVE"]
corridas = int(os.environ["NUXAI_CORRIDAS"])
reposo = int(os.environ["NUXAI_REPOSO"])
presion = os.environ["NUXAI_PRESION"] == "1"
oom = os.environ["NUXAI_OOM"] == "1"

s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
for _ in range(30):
    try:
        s.connect(ruta)
        break
    except OSError:
        time.sleep(1)
s.settimeout(0.5)
bufer = ""
resultado = open(salida, "w")

def anotar(linea):
    print(linea, flush=True)
    resultado.write(linea + "\n")
    resultado.flush()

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
    global n
    n += 1
    fin = f"FIN-{n}-"
    enviar(f"{cmd}; echo {fin}$?")
    return int(esperar(re.escape(fin) + r"(\d+)", t).group(1))

def sudo(cmd, t=600):
    return orden(f"echo '{clave}' | sudo -S -p '' sh -c '{cmd}'", t)

def copiar(local, remoto):
    """Copia un archivo a la VM por la consola serie, en trozos de 800 caracteres
    (una línea de terminal admite como mucho 4095)."""
    datos = base64.b64encode(open(local, "rb").read()).decode()
    orden(f": > {remoto}.b64")
    for i in range(0, len(datos), 800):
        orden(f"printf %s '{datos[i:i + 800]}' >> {remoto}.b64", 60)
    if orden(f"base64 -d {remoto}.b64 > {remoto} && chmod +x {remoto}") != 0:
        print(f"FALLO: no se pudo copiar {local}", file=sys.stderr)
        sys.exit(1)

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
    print(f"[{etapa}] sesión de consola abierta", flush=True)

def escritorio_listo(etapa):
    t = 600
    # La marca va partida (ESCRI""TORIO): la terminal repite la orden y, entera,
    # el eco cumpliría la espera antes de que el escritorio esté arriba (#130).
    enviar(f"for i in $(seq 1 {t // 5}); do pgrep -x labwc >/dev/null && pgrep -x lxqt-panel >/dev/null "
           f"&& {{ echo ESCRI\"\"TORIO=si; break; }}; sleep 5; done; "
           f"pgrep -x labwc >/dev/null || echo ESCRI\"\"TORIO=no")
    if esperar(r"ESCRITORIO=(\w+)", t + 60).group(1) != "si":
        print(f"FALLO [{etapa}]: la sesión gráfica (labwc + lxqt-panel) no arrancó", file=sys.stderr)
        sys.exit(1)

def reiniciar():
    enviar(f"echo '{clave}' | sudo -S -p '' systemctl reboot")

# Preparación: inicio de sesión automático (solo en la capa de prueba) y scripts.
arrancar_y_entrar("preparación")
sudo("mkdir -p /etc/sddm.conf.d && printf \"[Autologin]\\nUser=" + usuario +
     "\\nSession=lxqt-wayland.desktop\\n\" > /etc/sddm.conf.d/zz-prueba-autologin.conf")
copiar("tests/performance/ram-reposo.sh", "/tmp/ram-reposo.sh")
copiar("tests/performance/presion-memoria.py", "/tmp/presion-memoria.py")
copiar("tests/integration/oom-escritorio.sh", "/tmp/oom-escritorio.sh")
copiar("integrations/systemd/nuxai.slice", "/tmp/nuxai.slice")
sudo("install -m 0755 /tmp/ram-reposo.sh /tmp/presion-memoria.py /tmp/oom-escritorio.sh /usr/local/sbin/"
     " && install -D -m 0644 /tmp/nuxai.slice /usr/local/share/nuxai/nuxai.slice")
reiniciar()

campos = []
for c in range(1, corridas + 1):
    arrancar_y_entrar(f"corrida {c}")
    escritorio_listo(f"corrida {c}")
    enviar(f"echo '{clave}' | sudo -S -p '' /usr/local/sbin/ram-reposo.sh {reposo}")
    m = esperar(r"NUXAI-RAM ([^\r\n]+)", reposo + 300)
    anotar(f"NUXAI-RAM corrida={c} {m.group(1).strip()}")
    campos.append(dict(kv.split("=") for kv in m.group(1).split()))
    reiniciar()

for nombre, fn in (("MEDIANA", statistics.median), ("MAXIMO", max)):
    claves = [k for k in campos[0] if k != "total_kib"]
    valores = " ".join(f"{k}={int(fn(int(x[k]) for x in campos))}" for k in claves)
    anotar(f"NUXAI-RAM-{nombre} corridas={len(campos)} {valores} total_kib={campos[0]['total_kib']}")

if presion:
    # El sistema trae zram por defecto (systemd-zram-generator: mitad de la
    # RAM, tope 4 GiB, compresor por defecto del núcleo). "sin-swap" lo apaga.
    zram = "grep -q ^/dev/zram0 /proc/swaps"
    for swap in ("sin-swap", "zram"):
        for datos in ("mixtos", "aleatorios"):
            etapa = f"presión {swap} {datos}"
            arrancar_y_entrar(etapa)
            escritorio_listo(etapa)
            if swap == "zram" and sudo(zram) != 0:
                print("FALLO: el sistema instalado no tiene zram activo", file=sys.stderr)
                sys.exit(1)
            if swap == "sin-swap" and sudo("swapoff -a") != 0:
                print("FALLO: no se pudo apagar la swap", file=sys.stderr)
                sys.exit(1)
            orden("sleep 30")
            enviar(f"echo '{clave}' | sudo -S -p '' /usr/local/sbin/presion-memoria.py {datos} 6144 900")
            m = esperar(r"NUXAI-PRESION ([^\r\n]+)", 1200)
            anotar(f"NUXAI-PRESION swap={swap} {m.group(1).strip()}")
            reiniciar()

if oom:
    # Un proceso desbocado dentro de nuxai.slice (ADR 0018): tiene que morir
    # él y no el escritorio. Con zram activo, como viene el sistema.
    arrancar_y_entrar("oom")
    escritorio_listo("oom")
    orden("sleep 30")
    enviar(f"echo '{clave}' | sudo -S -p '' /usr/local/sbin/oom-escritorio.sh /usr/local/share/nuxai/nuxai.slice")
    m = esperar(r"NUXAI-OOM ([^\r\n]+)", 900)
    anotar(f"NUXAI-OOM {m.group(1).strip()}")
    if "resultado=oom-kill" not in m.group(1) or "escritorio=vivo" not in m.group(1):
        print("FALLO: el proceso del slice no murió por OOM o el escritorio murió", file=sys.stderr)
        sys.exit(1)
    reiniciar()
resultado.close()
PY
echo "Resultado en $trabajo/resultado.txt"
