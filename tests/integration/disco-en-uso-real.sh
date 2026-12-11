#!/usr/bin/env bash
# Prueba de regresión de "disco en uso" con volúmenes reales (no simulados).
# Complementa tests/unit/disco-en-uso.sh: aquí el disco es un archivo en un
# dispositivo loop con particiones, LUKS2, LVM, swap y sistemas de archivos de
# verdad, dentro de un contenedor ubuntu:26.04 con privilegios.
#
# Comprueba, para cada estado del disco, que:
#   1. distro/installer/disco-en-uso dice "en uso" (0) o "libre" (1), y
#   2. nuxai-instalar se niega a borrar ("no borro ...") cuando está en uso,
#      y la cabecera LUKS y los metadatos LVM siguen intactos.
# Cuando el disco está libre, nuxai-instalar pasa la comprobación y se detiene
# en el paso siguiente (no hay squashfs de la ISO en el contenedor), antes de
# tocar el disco. Solo se escribe en el archivo de prueba.
#
# Uso: tests/integration/disco-en-uso-real.sh   (necesita docker o podman y sudo)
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
if [ "$(id -u)" -ne 0 ]; then sudo_cmd=(sudo); fi

# shellcheck disable=SC2016  # el script corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm --privileged -v "$raiz:/repo:ro" "$imagen" bash -euo pipefail -c '
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null
apt-get install -y -qq --no-install-recommends cryptsetup-bin lvm2 fdisk e2fsprogs util-linux tzdata python3 >/dev/null
install -D -m 0755 /repo/distro/installer/disco-en-uso /usr/lib/nuxai/disco-en-uso
instalar=/repo/distro/installer/nuxai-instalar

# LVM sin udev (en el contenedor no hay udevd).
lvm_opc=(--config "activation { udev_sync = 0 udev_rules = 0 } devices { obtain_device_list_from_udev = 0 }")
trabajo="$(mktemp -d)"
img="$trabajo/disco.img"
truncate -s 600M "$img"
loop="$(losetup --show -f -P "$img")"
n="$(basename "$loop")"

# Nodos de las particiones: el /dev del contenedor no es devtmpfs.
nodos() {
  for p in /sys/class/block/"$n"p*; do
    [ -e "$p" ] || continue
    nodo="/dev/$(basename "$p")"
    [ -b "$nodo" ] || mknod "$nodo" b "$(cut -d: -f1 "$p/dev")" "$(cut -d: -f2 "$p/dev")"
  done
}
limpiar() {
  set +e
  for m in "$trabajo"/m*; do mountpoint -q "$m" && umount "$m"; done
  swapoff "${loop}p3" 2>/dev/null
  vgchange "${lvm_opc[@]}" -an nuxaiprueba >/dev/null 2>&1
  cryptsetup close nuxaiprueba 2>/dev/null
  dmsetup remove_all 2>/dev/null
  losetup -d "$loop"
  rm -rf "$trabajo"
}
trap limpiar EXIT

sfdisk --quiet "$loop" <<TABLA
label: gpt
size=150MiB, name=luks
size=150MiB, name=lvm
size=64MiB, name=swap
size=100MiB, name=ext4
TABLA
partx -u "$loop" 2>/dev/null || true
nodos
frase="$(head -c 18 /dev/urandom | base64)"
printf %s "$frase" | cryptsetup luksFormat -q --type luks2 --pbkdf pbkdf2 --pbkdf-force-iterations 1000 "${loop}p1" -
pvcreate "${lvm_opc[@]}" -q "${loop}p2" >/dev/null
vgcreate "${lvm_opc[@]}" -q nuxaiprueba "${loop}p2" >/dev/null
lvcreate "${lvm_opc[@]}" -q -an -Zn -L 64M -n datos nuxaiprueba >/dev/null
mkswap -q "${loop}p3"
mkfs.ext4 -q "${loop}p4"
huella() { { head -c 1M "${loop}p1"; head -c 1M "${loop}p2"; } | sha256sum; }
antes="$(huella)"

conf="$trabajo/instalar.conf"
cat >"$conf" <<CONF
DISCO=$loop
CONFIRMAR=BORRAR-TODO
USUARIO=prueba
CLAVE=$(head -c 12 /dev/urandom | base64)
FRASE_LUKS=$(head -c 12 /dev/urandom | base64)
CONF

fallas=0
ok() { echo "[disco-en-uso-real] OK: $*"; }
mal() { echo "[disco-en-uso-real] FALLA: $*"; fallas=$((fallas + 1)); }

# comprobar <nombre> <en_uso|libre>
comprobar() {
  local nombre="$1" esperado="$2" rc=0 salida
  /usr/lib/nuxai/disco-en-uso "$loop" >/dev/null 2>&1 || rc=$?
  if { [ "$esperado" = en_uso ] && [ "$rc" = 0 ]; } || { [ "$esperado" = libre ] && [ "$rc" = 1 ]; }; then
    ok "$nombre: disco-en-uso dice $esperado"
  else
    mal "$nombre: disco-en-uso salió con $rc, se esperaba $esperado"
  fi
  salida="$("$instalar" "$conf" 2>&1)" && rc=0 || rc=$?
  if [ "$esperado" = en_uso ]; then
    if [ "$rc" != 0 ] && grep -q "no borro $loop" <<<"$salida"; then
      ok "$nombre: nuxai-instalar se niega a borrar"
    else
      mal "$nombre: nuxai-instalar no se negó (código $rc): $salida"
    fi
  else
    if [ "$rc" != 0 ] && grep -q "no encuentro /cdrom" <<<"$salida"; then
      ok "$nombre: nuxai-instalar pasa la comprobación"
    else
      mal "$nombre: nuxai-instalar no pasó la comprobación (código $rc): $salida"
    fi
  fi
  if [ "$(huella)" = "$antes" ]; then
    ok "$nombre: cabeceras LUKS y LVM intactas"
  else
    mal "$nombre: el disco cambió"
  fi
}

comprobar "nada activo" libre

printf %s "$frase" | cryptsetup open "${loop}p1" nuxaiprueba -
comprobar "LUKS abierto sin montar" en_uso
mkfs.ext4 -q /dev/mapper/nuxaiprueba
antes="$(huella)"
mkdir "$trabajo/m1"
mount /dev/mapper/nuxaiprueba "$trabajo/m1"
comprobar "LUKS abierto y montado" en_uso
umount "$trabajo/m1"
cryptsetup close nuxaiprueba
comprobar "LUKS cerrado otra vez" libre

vgchange "${lvm_opc[@]}" -ay nuxaiprueba >/dev/null
comprobar "LVM activo sin montar" en_uso
mkfs.ext4 -q /dev/nuxaiprueba/datos
antes="$(huella)"
mkdir "$trabajo/m2"
mount /dev/nuxaiprueba/datos "$trabajo/m2"
comprobar "LVM activo y montado" en_uso
umount "$trabajo/m2"
vgchange "${lvm_opc[@]}" -an nuxaiprueba >/dev/null
comprobar "LVM desactivado otra vez" libre

swapon "${loop}p3"
comprobar "swap activa" en_uso
swapoff "${loop}p3"

mkdir "$trabajo/m3"
mount "${loop}p4" "$trabajo/m3"
comprobar "partición montada" en_uso
umount "$trabajo/m3"

comprobar "todo liberado" libre

if [ "$fallas" -ne 0 ]; then
  echo "[disco-en-uso-real] $fallas falla(s)"
  exit 1
fi
echo "[disco-en-uso-real] todo correcto"
'
