#!/usr/bin/env bash
# Conversar con el modelo local en Nuxai instalado, sin red y sin GPU, en la
# VM de 4 GB (#125, criterio del Sprint 5).
#
# Parte del disco que instala tests/installation/instalar-iso-qemu.sh (no lo
# modifica: trabaja sobre una capa qcow2) y arranca la VM SIN tarjeta de red.
# El modelo entra por un segundo disco virtual de solo lectura y se copia a
# /var/lib/nuxai/modelos/ comprobando su SHA-256 dentro de la VM (el comando
# para la persona llega con #124). Luego, con la sesión gráfica en marcha:
#   1. el usuario del escritorio (grupo nuxai) conversa por el AI Gateway, en
#      streaming y completa (tests/integration/conversar-cliente.py);
#   2. hay un solo llama-server, se mide su PSS y la RAM disponible;
#   3. el motor y el gateway corren con su perfil AppArmor en modo enforce y el
#      escritorio sigue vivo (labwc y lxqt-panel);
#   4. tras la inactividad el motor se detiene;
#   5. el asistente (#182) se abre con Súper+Espacio, responde con el motor
#      parado (lo carga) y se lee por accesibilidad; se mide su ventana y su
#      PSS (tests/integration/asistente-vm-guion.py).
# El primer token es siempre en frío: el modelo se copia antes de reiniciar y
# no se lee hasta la primera petición; además se sueltan las cachés de página
# justo antes. Con NUXAI_LECTURA_MBS el disco del sistema (donde queda el
# modelo) se limita a esos MB/s de lectura con throttling.bps-read de QEMU,
# para simular un HDD, eMMC o USB lento (#158).
#
# Uso: NUXAI_MODELO_GGUF=ruta/Qwen3.5-2B-Q4_K_M.gguf tests/integration/conversar-vm.sh [bios|sb]
# Variables: NUXAI_RAM_MB (4096), NUXAI_CPUS (2), NUXAI_TIMEOUT (1800 s por espera),
#   NUXAI_LECTURA_MBS (sin límite; MB/s de lectura del disco del sistema).
# Otro modelo (medición, ADR 0032): NUXAI_MODELO_ARCHIVO, NUXAI_MODELO_SUMA y
# NUXAI_MODELO_ID; la prueba lo pone en /etc/nuxai/motor.conf de la VM.
# Resultado: out/conversar/resultado.txt con las líneas NUXAI-CONVERSAR, NUXAI-MOTOR
# y NUXAI-ASISTENTE.
set -euo pipefail

cd "$(dirname "$0")/../.."
modo="${1:-bios}"
case "$modo" in bios | sb) ;; *)
  echo "Uso: $0 [bios|sb]" >&2
  exit 2
  ;;
esac
# Modelo inicial (#115, integrations/systemd/motor.conf), salvo que se pida otro.
archivo="${NUXAI_MODELO_ARCHIVO:-Qwen3.5-2B-Q4_K_M.gguf}"
suma="${NUXAI_MODELO_SUMA:-aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223}"
modelo_id="${NUXAI_MODELO_ID:-qwen3.5-2b}"
case "$archivo" in */* | *[!A-Za-z0-9._-]*) echo "Nombre de modelo no válido: $archivo" >&2; exit 2 ;; esac
case "$modelo_id" in "" | *[!a-z0-9._-]*) echo "Id de modelo no válido: $modelo_id" >&2; exit 2 ;; esac
case "$suma" in *[!0-9a-f]*) echo "Suma no válida" >&2; exit 2 ;; esac
[ "${#suma}" -eq 64 ] || { echo "Suma no válida" >&2; exit 2; }
modelo="${NUXAI_MODELO_GGUF:?falta NUXAI_MODELO_GGUF con la ruta de $archivo}"
base="out/instalar-$modo"
if [ ! -f "$base/disco.qcow2" ] || [ ! -f "$base/instalar.conf" ]; then
  echo "Falta un disco instalado: corre antes tests/installation/instalar-iso-qemu.sh $modo" >&2
  exit 1
fi
for b in qemu-system-x86_64 qemu-img python3 sha256sum; do
  command -v "$b" >/dev/null || { echo "Falta $b" >&2; exit 1; }
done
echo "${suma}  ${modelo}" | sha256sum -c --quiet - || { echo "La suma del modelo no coincide: no se usa" >&2; exit 1; }
tamano="$(stat -c %s "$modelo")"

trabajo="out/conversar"
rm -rf "$trabajo"
mkdir -p "$trabajo"
chmod 0700 "$trabajo"
disco="$trabajo/disco.qcow2"
qemu-img create -q -f qcow2 -b "$(realpath "$base/disco.qcow2")" -F qcow2 "$disco"
# Disco del modelo: el GGUF tal cual, alargado a un múltiplo de 512 bytes
# (tamaño de sector); dentro se leen solo sus $tamano bytes.
cp --reflink=auto "$modelo" "$trabajo/modelo.raw"
truncate -s $(((tamano + 511) / 512 * 512)) "$trabajo/modelo.raw"
log="$trabajo/serie.log"
: >"$log"
lectura="${NUXAI_LECTURA_MBS:-}"
limite_disco=""
if [ -n "$lectura" ]; then
  case "$lectura" in *[!0-9]* | 0*) echo "NUXAI_LECTURA_MBS debe ser un entero positivo sin ceros a la izquierda" >&2; exit 2 ;; esac
  limite_disco=",throttling.bps-read=$((lectura * 1000 * 1000))"
fi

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
if [ -w /dev/kvm ]; then acel=(-enable-kvm -cpu host); else echo "Aviso: sin KVM, será muy lento." >&2; fi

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

# Sin -nic: QEMU no crea ninguna tarjeta de red (-nic none).
qemu-system-x86_64 -machine "$maquina" "${acel[@]}" "${firmware[@]}" "${tpm[@]}" \
  -m "${NUXAI_RAM_MB:-4096}" -smp "${NUXAI_CPUS:-2}" \
  -drive "file=$disco,if=virtio,format=qcow2$limite_disco" \
  -drive "file=$trabajo/modelo.raw,if=virtio,format=raw,readonly=on" -boot c \
  -vga std -display none -nic none \
  -chardev "socket,id=s0,path=$trabajo/serie.sock,server=on,wait=off,logfile=$log" \
  -serial chardev:s0 &
qpid=$!
sleep 2

NUXAI_CONF="$base/instalar.conf" NUXAI_TAMANO="$tamano" NUXAI_SUMA="$suma" NUXAI_ARCHIVO="$archivo" NUXAI_ID="$modelo_id" \
  python3 - "$trabajo/serie.sock" "${NUXAI_TIMEOUT:-1800}" "$trabajo/resultado.txt" <<'PY'
import base64, os, re, socket, sys, time

ruta, limite, salida = sys.argv[1], int(sys.argv[2]), sys.argv[3]
conf = dict(l.split("=", 1) for l in open(os.environ["NUXAI_CONF"]).read().splitlines() if "=" in l)
frase, usuario, clave = conf["FRASE_LUKS"], conf["USUARIO"], conf["CLAVE"]
tamano, suma, archivo = os.environ["NUXAI_TAMANO"], os.environ["NUXAI_SUMA"], os.environ["NUXAI_ARCHIVO"]
modelo_id = os.environ["NUXAI_ID"]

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

def fallo(msg):
    print(f"FALLO: {msg}", file=sys.stderr)
    sys.exit(1)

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
    fallo(f"no apareció {patron!r} en {t}s")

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
    """Copia un archivo a la VM por la consola serie, en trozos de 800 caracteres."""
    datos = base64.b64encode(open(local, "rb").read()).decode()
    orden(f": > {remoto}.b64")
    for i in range(0, len(datos), 800):
        orden(f"printf %s '{datos[i:i + 800]}' >> {remoto}.b64", 60)
    if orden(f"base64 -d {remoto}.b64 > {remoto} && chmod +x {remoto}") != 0:
        fallo(f"no se pudo copiar {local}")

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

def escritorio_vivo():
    return orden("pgrep -x labwc >/dev/null && pgrep -x lxqt-panel >/dev/null", 60) == 0

# Las marcas que se esperan (ESCRITORIO=, PARADO=) se escriben partidas con
# comillas vacías: la terminal repite la orden y su texto no debe coincidir.

# Preparación: modelo, inactividad corta (solo en la capa de prueba), inicio
# de sesión automático y cliente.
arrancar_y_entrar("preparación")
if orden("python3 -c 'import socket; socket.create_connection((\"192.0.2.1\", 443), 3)' 2>/dev/null", 60) == 0:
    fallo("la VM tiene red y la prueba es sin red")
if orden("test -z \"$(ls /sys/class/net | grep -vx lo)\"", 60) != 0:
    fallo("la VM tiene una interfaz de red además de lo")
destino = f"/var/lib/nuxai/modelos/{archivo}"
if sudo(f"head -c {tamano} /dev/vdb > {destino}.part"
        f" && echo \"{suma}  {destino}.part\" | sha256sum -c --quiet -"
        f" && chmod 0644 {destino}.part && mv {destino}.part {destino}", 900) != 0:
    fallo("no se pudo copiar el modelo o su suma no coincide dentro de la VM")
sudo("sed -i s/^NUXAI_INACTIVIDAD=.*/NUXAI_INACTIVIDAD=30s/ /etc/nuxai/motor.conf")
if sudo(f"sed -i -e s#^NUXAI_MODELO=.*#NUXAI_MODELO={destino}# -e s/^NUXAI_MODELO_ID=.*/NUXAI_MODELO_ID={modelo_id}/"
        " /etc/nuxai/motor.conf") != 0:
    fallo("no se pudo poner el modelo en motor.conf")
sudo("mkdir -p /etc/sddm.conf.d && printf \"[Autologin]\\nUser=" + usuario +
     "\\nSession=lxqt-wayland.desktop\\n\" > /etc/sddm.conf.d/zz-prueba-autologin.conf")
copiar("tests/integration/conversar-cliente.py", "/tmp/conversar-cliente.py")
sudo("install -m 0755 /tmp/conversar-cliente.py /usr/local/bin/conversar-cliente.py")
copiar("tests/integration/asistente-vm-guion.py", "/tmp/asistente-vm-guion.py")
sudo("install -m 0755 /tmp/asistente-vm-guion.py /usr/local/bin/asistente-vm-guion.py")
enviar(f"echo '{clave}' | sudo -S -p '' systemctl reboot")

arrancar_y_entrar("conversación")
enviar("for i in $(seq 1 120); do pgrep -x labwc >/dev/null && pgrep -x lxqt-panel >/dev/null "
       "&& { echo ESCRI\"\"TORIO=si; break; }; sleep 5; done; pgrep -x labwc >/dev/null || echo ESCRI\"\"TORIO=no")
if esperar(r"ESCRITORIO=(\w+)", 700).group(1) != "si":
    fallo("la sesión gráfica (labwc + lxqt-panel) no arrancó")
orden("sleep 20")
if orden("id -nG | tr \" \" \"\\n\" | grep -qx nuxai", 60) != 0:
    fallo(f"{usuario} no está en el grupo nuxai")
if orden("pgrep -x llama-server >/dev/null", 60) == 0:
    fallo("llama-server corre antes de la primera petición")
# Primer token en frío: nada del modelo en la caché de página.
if sudo("sync && echo 3 > /proc/sys/vm/drop_caches", 120) != 0:
    fallo("no se pudieron soltar las cachés de página")

enviar(f"/usr/local/bin/conversar-cliente.py --modelo {modelo_id} --timeout 900")
m = esperar(r"NUXAI-CONVERSAR ([^\r\n]+)", 1200)
anotar(f"NUXAI-CONVERSAR {m.group(1).strip()}")
if "stream=ok" not in m.group(1) or "completa=ok" not in m.group(1):
    fallo("el modelo no respondió por el gateway")

# Motor: uno solo, su memoria y la del sistema justo después de conversar.
enviar("echo MOTORES=$(pgrep -cx llama-server)")
motores = esperar(r"MOTORES=(\d+)", 60).group(1)
enviar(f"echo '{clave}' | sudo -S -p '' sh -c 'p=$(pgrep -x llama-server | head -1); "
       "echo PSS_MIB=$(awk \"/^Pss:/{{print int(\\$2/1024)}}\" /proc/$p/smaps_rollup)'")
pss = esperar(r"PSS_MIB=(\d+)", 60).group(1)
# Ubuntu puede apilar el perfil sobre "unconfined"; el perfil manda igual.
perfiles = sudo("for x in llama-server:nuxai-motor nuxai-ai-core:nuxai-ai-core; do "
                "p=$(pgrep -f /${x%%:*} | head -1); "
                "grep -qE \"^${x##*:}(//&unconfined)? \\(enforce\\)\" /proc/$p/attr/apparmor/current || exit 1; done", 60)
enviar("echo DISPONIBLE_MIB=$(awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo)")
disponible = esperar(r"DISPONIBLE_MIB=(\d+)", 60).group(1)
escritorio = "vivo" if escritorio_vivo() else "muerto"

# Inactividad (30 s en esta prueba): el motor se detiene.
enviar("for i in $(seq 1 36); do pgrep -x llama-server >/dev/null || { echo PARA\"\"DO=si; break; }; "
       "sleep 5; done; pgrep -x llama-server >/dev/null && echo PARA\"\"DO=no")
parado = esperar(r"PARADO=(\w+)", 300).group(1)
anotar(f"NUXAI-MOTOR motores={motores} pss_mib={pss} disponible_mib={disponible} "
       f"escritorio={escritorio} parado_por_inactividad={parado}")
if motores != "1":
    fallo(f"se esperaba un solo llama-server y hay {motores}")
if perfiles != 0:
    fallo("el motor o el gateway no corren con su perfil AppArmor en modo enforce")
if escritorio != "vivo":
    fallo("el escritorio murió durante la inferencia")
if parado != "si":
    fallo("el motor no se detuvo tras la inactividad")

# Asistente (#182): Súper+Espacio, pregunta y respuesta leídas por
# accesibilidad, con el motor parado (tiene que cargarlo).
enviar("/usr/local/bin/asistente-vm-guion.py --timeout 900 2>&1")
m = esperar(r"(NUXAI-ASISTENTE [^\r\n]+|ASISTENTE-FALLO[^\r\n]*)", 1200)
anotar(m.group(1).strip())
if not m.group(1).startswith("NUXAI-ASISTENTE") or "respuesta=ok" not in m.group(1):
    leer()
    fallo(f"el asistente no conversó: {m.group(1).strip()} {bufer[:400]!r}")
if "cerrado_con_esc=si" not in m.group(1):
    fallo("Esc no cerró el asistente")
resultado.close()
PY
# Cada línea dice con cuánta RAM se midió (4 y 8 GB en el CI, #131), con qué
# límite de lectura del disco (#158) y con qué modelo (ADR 0032).
sed -i -E "s/^(NUXAI-CONVERSAR|NUXAI-MOTOR) /\1 ram_mb=${NUXAI_RAM_MB:-4096} lectura_mbs=${lectura:-sin-limite} modelo=${modelo_id} /" "$trabajo/resultado.txt"
echo "Resultado en $trabajo/resultado.txt"
