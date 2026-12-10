#!/usr/bin/env bash
# Crea desde cero la VM de desarrollo de Nuxai (Sprint 1, issue #2):
# Ubuntu 26.04 mínimo + LXQt + labwc en Wayland, con UEFI (Secure Boot)
# y TPM 2.0 virtual. No necesita root.
#
# 1. Descarga la imagen cloud mínima oficial de Ubuntu 26.04 y verifica la
#    firma de SHA256SUMS con el llavero ubuntu-cloudimage-keyring.
# 2. Crea un disco nuevo encima de esa imagen y una semilla cloud-init con
#    las listas de distro/packages/ y los archivos de distro/*/etc y
#    distro/*/usr/share.
# 3. Arranca la VM: el primer arranque instala el escritorio y reinicia en
#    la pantalla de inicio (SDDM, ADR 0010 propuesto).
#
# Uso:
#   scripts/setup/create-dev-vm.sh              crea la VM y la abre en una ventana
#   scripts/setup/create-dev-vm.sh --sin-ventana    sin ventana (acceso por SSH)
#   scripts/setup/create-dev-vm.sh --prueba         sin ventana, con inicio
#       automático; comprueba la sesión Wayland por SSH y apaga la VM
#   scripts/setup/create-dev-vm.sh --solo-semilla DIR   solo genera la semilla
#       cloud-init en DIR (la usa tests/unit/semilla-cloud-init.sh)
#
# Variables: NUXAI_VM_DIR (~/.cache/nuxai/vm), NUXAI_RAM_MB (4096),
#   NUXAI_CPUS (2), NUXAI_DISCO (30G), NUXAI_SSH_PUERTO (2222),
#   NUXAI_ESPERA_MIN (minutos máximos de --prueba; 30 con KVM, 180 sin KVM).
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
URL_BASE=https://cloud-images.ubuntu.com/minimal/releases/resolute/release
IMAGEN=ubuntu-26.04-minimal-cloudimg-amd64.img
LLAVERO=/usr/share/keyrings/ubuntu-cloudimage-keyring.gpg
FIRMWARE_CODE=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
FIRMWARE_VARS=/usr/share/OVMF/OVMF_VARS_4M.ms.fd
USUARIO=nuxai

modo=ventana
semilla_dir=""
case "${1:-}" in
  "") ;;
  --sin-ventana) modo=sin-ventana ;;
  --prueba) modo=prueba ;;
  --solo-semilla)
    modo=semilla
    semilla_dir="${2:?Uso: $0 --solo-semilla DIR}"
    ;;
  *) echo "Uso: $0 [--sin-ventana | --prueba | --solo-semilla DIR]" >&2; exit 2 ;;
esac

vm_dir="${NUXAI_VM_DIR:-$HOME/.cache/nuxai/vm}"
ram="${NUXAI_RAM_MB:-4096}"
cpus="${NUXAI_CPUS:-2}"
disco_tam="${NUXAI_DISCO:-30G}"
puerto="${NUXAI_SSH_PUERTO:-2222}"

log() { echo "[dev-vm] $*"; }
falta() { echo "[dev-vm] Falta $1. Ejecuta scripts/setup/dev-env.sh" >&2; exit 1; }

# Paquetes de las listas, sin comentarios ni líneas vacías.
paquetes() {
  sed -e 's/#.*//' -e 's/[[:space:]]//g' "$@" | grep -v '^$'
}

# Escribe la semilla cloud-init (user-data, meta-data) en $1.
# $2: clave pública SSH. $3: hash de la contraseña. $4: "si" para inicio automático.
generar_semilla() {
  local destino="$1" clave_pub="$2" hash="$3" autologin="$4"
  mkdir -p "$destino"
  printf 'instance-id: nuxai-dev-%s\nlocal-hostname: nuxai-dev\n' "$(date +%s)" >"$destino/meta-data"
  {
    echo "#cloud-config"
    echo "# Generado por scripts/setup/create-dev-vm.sh. No editar a mano."
    echo "users:"
    echo "  - name: $USUARIO"
    echo "    gecos: Nuxai"
    echo "    shell: /bin/bash"
    echo "    groups: [sudo]"
    echo "    lock_passwd: false"
    echo "    passwd: '$hash'"
    echo "    ssh_authorized_keys:"
    echo "      - $clave_pub"
    echo "ssh_pwauth: false"
    echo "# Igual que en la prueba de sesión: solo lo que dicen las listas."
    echo "apt:"
    echo "  conf: |"
    echo "    APT::Install-Recommends \"false\";"
    echo "package_update: true"
    echo "packages:"
    echo "  - openssh-server"
    paquetes "$raiz/distro/packages/base.list" "$raiz/distro/packages/escritorio.list" | sed 's/^/  - /'
    echo "write_files:"
    local dir archivo relativo prefijo
    for dir in "$raiz"/distro/*/etc "$raiz"/distro/*/usr/share; do
      [ -d "$dir" ] || continue
      prefijo="${dir#"$raiz"/distro/*/}"   # etc o usr/share
      while IFS= read -r -d '' archivo; do
        relativo="${archivo#"$dir"/}"
        echo "  - path: /$prefijo/$relativo"
        echo "    owner: root:root"
        echo "    permissions: '0644'"
        echo "    encoding: b64"
        echo "    content: $(base64 -w0 "$archivo")"
      done < <(find "$dir" -type f -print0 | sort -z)
    done
    if [ "$autologin" = si ]; then
      echo "  - path: /etc/sddm.conf.d/90-nuxai-prueba.conf"
      echo "    owner: root:root"
      echo "    permissions: '0644'"
      echo "    content: |"
      echo "      # Solo para create-dev-vm.sh --prueba: inicio de sesión automático."
      echo "      [Autologin]"
      echo "      User=$USUARIO"
      echo "      Session=lxqt-wayland.desktop"
      echo "  - path: /etc/sudoers.d/90-nuxai-prueba"
      echo "    owner: root:root"
      echo "    permissions: '0440'"
      echo "    content: |"
      echo "      # Solo para create-dev-vm.sh --prueba: quitar el inicio automático"
      echo "      # antes de cerrar sesión y comprobar la pantalla de inicio."
      echo "      $USUARIO ALL=(root) NOPASSWD: /usr/bin/rm -f /etc/sddm.conf.d/90-nuxai-prueba.conf"
    fi
    echo "runcmd:"
    echo "  # Sin sesión X11: se aparta la entrada de LXQt en X11 con dpkg-divert,"
    echo "  # que sobrevive a las actualizaciones del paquete."
    echo "  - [dpkg-divert, --local, --rename, --divert, /usr/share/xsessions/lxqt.desktop.nuxai-x11, --add, /usr/share/xsessions/lxqt.desktop]"
    echo "  - [systemctl, set-default, graphical.target]"
    echo "  - [systemctl, enable, sddm.service]"
    echo "final_message: \"NUXAI-VM-LISTA tras \$UPTIME s\""
    echo "power_state:"
    echo "  mode: reboot"
    echo "  message: Reinicio para entrar al escritorio"
    echo "  condition: true"
  } >"$destino/user-data"
}

if [ "$modo" = semilla ]; then
  # shellcheck disable=SC2016  # hash ficticio, sin expansión a propósito
  generar_semilla "$semilla_dir" "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPRUEBAPRUEBAPRUEBAPRUEBAPRUEBAPRUEBAPRUEBA nuxai-prueba" \
    '$6$prueba$noesunhashreal' si
  log "semilla en $semilla_dir"
  exit 0
fi

for b in qemu-system-x86_64 qemu-img swtpm cloud-localds gpgv ssh ssh-keygen openssl curl sha256sum; do
  command -v "$b" >/dev/null 2>&1 || falta "$b"
done
for f in "$LLAVERO" "$FIRMWARE_CODE" "$FIRMWARE_VARS"; do
  [ -r "$f" ] || falta "$f"
done

mkdir -p "$vm_dir"
chmod 700 "$vm_dir"
cd "$vm_dir"

# 1. Imagen base verificada (se reutiliza si la suma coincide).
log "verificando la firma de SHA256SUMS ($URL_BASE)"
curl -fsSL --proto '=https' -o SHA256SUMS "$URL_BASE/SHA256SUMS"
curl -fsSL --proto '=https' -o SHA256SUMS.gpg "$URL_BASE/SHA256SUMS.gpg"
gpgv --keyring "$LLAVERO" SHA256SUMS.gpg SHA256SUMS 2>/dev/null \
  || { echo "[dev-vm] La firma de SHA256SUMS no es válida" >&2; exit 1; }
grep -E " \*?$IMAGEN\$" SHA256SUMS | sed 's/ \*/  /' >imagen.sha256
[ -s imagen.sha256 ] || { echo "[dev-vm] $IMAGEN no está en SHA256SUMS" >&2; exit 1; }
if ! sha256sum --status -c imagen.sha256 2>/dev/null; then
  log "descargando $IMAGEN"
  curl -fL -# --proto '=https' -o "$IMAGEN.parcial" "$URL_BASE/$IMAGEN"
  mv "$IMAGEN.parcial" "$IMAGEN"
  sha256sum -c imagen.sha256 || { echo "[dev-vm] La suma de $IMAGEN no coincide" >&2; exit 1; }
fi
log "imagen verificada: $(cut -d' ' -f1 imagen.sha256)"

# 2. Disco, claves y semilla nuevos en cada ejecución ("desde cero").
rm -f disco.qcow2 semilla.img vars.fd serie.log
rm -rf tpm semilla
qemu-img create -q -f qcow2 -F qcow2 -b "$vm_dir/$IMAGEN" disco.qcow2 "$disco_tam"
cp "$FIRMWARE_VARS" vars.fd
mkdir -p tpm
[ -f clave_ssh ] || ssh-keygen -q -t ed25519 -N '' -C nuxai-dev-vm -f clave_ssh
if [ ! -f contrasena ]; then
  (umask 077; openssl rand -base64 12 >contrasena)
fi
hash="$(openssl passwd -6 -stdin <contrasena)"
autologin=no
[ "$modo" = prueba ] && autologin=si
generar_semilla semilla "$(cat clave_ssh.pub)" "$hash" "$autologin"
cloud-localds semilla.img semilla/user-data semilla/meta-data

# 3. TPM y QEMU.
swtpm_pid=""
qemu_pid=""
# shellcheck disable=SC2317,SC2329  # se invoca desde trap
limpiar() {
  if [ -n "$qemu_pid" ]; then kill "$qemu_pid" 2>/dev/null || true; fi
  if [ -n "$swtpm_pid" ]; then kill "$swtpm_pid" 2>/dev/null || true; fi
}
trap limpiar EXIT

swtpm socket --tpm2 --tpmstate dir="$vm_dir/tpm" \
  --ctrl type=unixio,path="$vm_dir/tpm.sock" --terminate &
swtpm_pid=$!
for _ in $(seq 50); do [ -S "$vm_dir/tpm.sock" ] && break; sleep 0.1; done

acel=(-accel tcg)
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then acel=(-accel kvm -cpu host); fi

pantalla=(-display default -device virtio-vga)
[ "$modo" != ventana ] && pantalla=(-display none -device virtio-vga)

log "arrancando (${acel[1]}, ${ram} MB, ${cpus} CPU). SSH: ssh -i $vm_dir/clave_ssh -p $puerto $USUARIO@127.0.0.1"
log "contraseña de $USUARIO en $vm_dir/contrasena"
qemu-system-x86_64 \
  "${acel[@]}" \
  -machine q35,smm=on \
  -global driver=cfi.pflash01,property=secure,value=on \
  -m "$ram" -smp "$cpus" \
  -drive if=pflash,format=raw,unit=0,readonly=on,file="$FIRMWARE_CODE" \
  -drive if=pflash,format=raw,unit=1,file="$vm_dir/vars.fd" \
  -chardev socket,id=chrtpm,path="$vm_dir/tpm.sock" \
  -tpmdev emulator,id=tpm0,chardev=chrtpm \
  -device tpm-tis,tpmdev=tpm0 \
  -drive file="$vm_dir/disco.qcow2",if=virtio,format=qcow2 \
  -drive file="$vm_dir/semilla.img",if=virtio,format=raw,readonly=on \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:"$puerto"-:22 \
  "${pantalla[@]}" \
  -serial file:"$vm_dir/serie.log" -monitor none &
qemu_pid=$!

if [ "$modo" != prueba ]; then
  log "el primer arranque instala el escritorio y reinicia solo (varios minutos con KVM)."
  log "progreso: tail -f $vm_dir/serie.log"
  wait "$qemu_pid"
  exit 0
fi

# --prueba: espera a cloud-init, al reinicio y a la sesión, y la comprueba.
espera_def=30
[ "${acel[1]}" = tcg ] && espera_def=180
limite=$(( $(date +%s) + ${NUXAI_ESPERA_MIN:-$espera_def} * 60 ))
inicio=$(date +%s)
esperar() {  # $1: descripción; resto: comando que debe tener éxito
  local que="$1"; shift
  until "$@" >/dev/null 2>&1; do
    kill -0 "$qemu_pid" 2>/dev/null || { echo "[dev-vm] FALLA: QEMU terminó esperando $que" >&2; return 1; }
    [ "$(date +%s)" -lt "$limite" ] || { echo "[dev-vm] FALLA: tiempo agotado esperando $que" >&2; return 1; }
    sleep 10
  done
  log "$que tras $(( $(date +%s) - inicio )) s"
}
ssh_vm() {
  ssh -i "$vm_dir/clave_ssh" -p "$puerto" -o BatchMode=yes -o ConnectTimeout=5 \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
    "$USUARIO@127.0.0.1" "$@"
}

esperar "cloud-init terminó (NUXAI-VM-LISTA)" grep -q NUXAI-VM-LISTA "$vm_dir/serie.log"
sleep 20  # deja que la VM reinicie
esperar "SSH tras el reinicio" ssh_vm true
esperar "lxqt-panel en marcha" ssh_vm pgrep -u "$USUARIO" -x lxqt-panel
sleep 10

# Las comprobaciones corren dentro de la VM, como el usuario, sin sudo.
fallos=0
# Servicios esenciales (#31), con la sesión gráfica abierta. El SSH de esta
# VM de desarrollo es el único puerto extra permitido.
ssh_vm 'cat > /tmp/servicios.list' <"$raiz/distro/base/servicios.list"
if ! ssh_vm 'NUXAI_ESCUCHA_EXTRA="tcp/22" bash -s -- /tmp/servicios.list' \
  <"$raiz/tests/integration/servicios-base.sh"; then
  fallos=1
fi
if ssh_vm 'bash -s' <<'DENTRO'; then :; else fallos=1; fi
set -u
f=0
ok()    { echo "[vm] OK: $*"; }
falla() { echo "[vm] FALLA: $*"; f=$((f + 1)); }
systemctl is-active --quiet sddm && ok "sddm activo" || falla "sddm no está activo"
for p in labwc lxqt-session lxqt-panel; do
  pgrep -u "$USER" -x "$p" >/dev/null && ok "$p corre como $USER" || falla "$p no corre"
done
sid="$(loginctl list-sessions --no-legend | awk -v u="$USER" '$3==u {print $1; exit}')"
tipo="$(loginctl show-session "$sid" -p Type --value 2>/dev/null)"
[ "$tipo" = wayland ] && ok "logind: sesión $sid de tipo wayland" || falla "logind: tipo de sesión '$tipo'"
panel="$(pgrep -u "$USER" -x lxqt-panel | head -1)"
if tr '\0' '\n' <"/proc/$panel/environ" | grep -qx 'XDG_SESSION_TYPE=wayland'; then
  ok "XDG_SESSION_TYPE=wayland en la sesión"
else
  falla "XDG_SESSION_TYPE no es wayland"
fi
grep -q 'platforms/libqxcb' "/proc/$panel/maps" && falla "el panel usa xcb (X11)" || ok "el panel no usa xcb"
[ -e /usr/share/xsessions/lxqt.desktop ] && falla "existe la sesión X11 de LXQt" || ok "sin sesión X11 de LXQt"
pgrep -x Xorg >/dev/null && falla "hay un servidor Xorg" || ok "sin servidor Xorg"
# Pantalla de inicio (ADR 0010, issue #38): se quita el inicio automático y
# se cierra la sesión como lo hace el menú de LXQt (método logout de
# org.lxqt.session). SDDM debe volver a mostrar el greeter en Wayland, con
# labwc como usuario sddm y sin Xorg. (No se usa loginctl terminate-session:
# SDDM 0.21 lo trata como un fallo de sddm-helper y no vuelve al greeter.)
sudo -n /usr/bin/rm -f /etc/sddm.conf.d/90-nuxai-prueba.conf || falla "no se pudo quitar el inicio automático"
DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" dbus-send --session \
  --dest=org.lxqt.session --type=method_call /LXQtSession org.lxqt.session.logout \
  || falla "no se pudo pedir el cierre de sesión a lxqt-session"
cerrada=no
for _ in $(seq 60); do
  pgrep -u "$USER" -x lxqt-panel >/dev/null || { cerrada=si; break; }
  sleep 2
done
[ "$cerrada" = si ] && ok "la sesión gráfica se cerró" || falla "lxqt-panel sigue corriendo tras cerrar sesión"
pgrep -u "$USER" -x labwc >/dev/null && falla "labwc del usuario sigue corriendo" || ok "labwc del usuario terminó"
greeter=""
for _ in $(seq 60); do
  greeter="$(pgrep -u sddm -f sddm-greeter || true)"
  [ -n "$greeter" ] && break
  sleep 5
done
[ -n "$greeter" ] && ok "el greeter de SDDM corre como sddm" || falla "el greeter de SDDM no arrancó"
pgrep -u sddm -x labwc >/dev/null && ok "labwc es el compositor del greeter (usuario sddm)" || falla "labwc no corre como sddm"
pgrep -u root -x labwc >/dev/null && falla "labwc corre como root"
pgrep -x Xorg >/dev/null && falla "el greeter usa Xorg" || ok "greeter sin Xorg"
exit "$f"
DENTRO
if [ "$fallos" -ne 0 ]; then
  log "FALLA: alguna comprobación falló. Registro serie: $vm_dir/serie.log"
  exit 1
fi
log "todas las comprobaciones pasaron en $(( $(date +%s) - inicio )) s; se apaga la VM"
