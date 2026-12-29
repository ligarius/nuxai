#!/usr/bin/env bash
# Construye la ISO de Nuxai (método del ADR 0007): raíz con mmdebstrap desde
# una instantánea fija del archivo de Ubuntu, imagen live con casper y squashfs,
# y arranque híbrido BIOS + UEFI con shim y GRUB firmados por Canonical.
#
# Corre como root dentro de Ubuntu 26.04 (contenedor o máquina). Normalmente
# no se llama a mano: lo lanza scripts/build/build-iso.sh dentro de un contenedor.
#
# Uso: distro/image-build/construir-iso.sh <repo> <salida>
#
# Variables:
#   NUXAI_SNAPSHOT  instantánea de snapshot.ubuntu.com (AAAAMMDDTHHMMSSZ).
#                   Fija la versión de cada paquete: misma instantánea, mismos paquetes.
#   NUXAI_VERSION   versión que va en el nombre de la ISO (por defecto la fecha de la instantánea).
#   NUXAI_MIRROR    espejo base (por defecto https://snapshot.ubuntu.com/ubuntu/$NUXAI_SNAPSHOT).
#                   Con otro espejo la ISO NO queda anclada a la instantánea.
#   NUXAI_POOL_RAPIDO  espejo rápido solo para los .deb (por ejemplo
#                   http://azure.archive.ubuntu.com/ubuntu en GitHub). Los índices
#                   firmados siguen saliendo de la instantánea, así que la ISO
#                   queda anclada a ella (espejo-anclado.py). No se combina con
#                   NUXAI_MIRROR.
set -euo pipefail

repo="$(cd "${1:?falta la ruta del repositorio}" && pwd)"
salida="${2:?falta la carpeta de salida}"
mkdir -p "$salida"
salida="$(cd "$salida" && pwd)"

snapshot="${NUXAI_SNAPSHOT:-20261210T000000Z}"
if [[ ! "$snapshot" =~ ^[0-9]{8}T[0-9]{6}Z$ ]]; then
  echo "NUXAI_SNAPSHOT no tiene el formato AAAAMMDDTHHMMSSZ: $snapshot" >&2
  exit 2
fi
mirror="${NUXAI_MIRROR:-https://snapshot.ubuntu.com/ubuntu/$snapshot}"
version="${NUXAI_VERSION:-${snapshot:0:8}}"
suite=resolute
componentes="main universe"
# Fecha fija para todo lo que se escriba en la imagen (squashfs, ISO).
SOURCE_DATE_EPOCH="$(date -u -d "${snapshot:0:4}-${snapshot:4:2}-${snapshot:6:2} ${snapshot:9:2}:${snapshot:11:2}:${snapshot:13:2}" +%s)"
export SOURCE_DATE_EPOCH

trabajo="$(mktemp -d /var/tmp/nuxai-iso.XXXXXX)"
raiz="$trabajo/raiz"
iso="$trabajo/iso"
arranque="$trabajo/arranque"
espejo_pid=""
limpiar() {
  if [ -n "$espejo_pid" ]; then
    kill "$espejo_pid" 2>/dev/null || true
    wait "$espejo_pid" 2>/dev/null || true
  fi
  rm -rf "$trabajo" /var/tmp/nuxai-rust
}
trap limpiar EXIT

paso() { echo "[construir-iso] $*"; }

# Lee listas de paquetes: un paquete por línea, "#" comenta.
leer_lista() { sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$@"; }

if [ -n "${NUXAI_POOL_RAPIDO:-}" ] && [ -n "${NUXAI_MIRROR:-}" ]; then
  echo "NUXAI_POOL_RAPIDO y NUXAI_MIRROR no se combinan: con NUXAI_MIRROR la ISO no queda anclada" >&2
  exit 2
fi
paso "instantánea $snapshot, espejo $mirror${NUXAI_POOL_RAPIDO:+ (paquetes desde $NUXAI_POOL_RAPIDO)}"
export DEBIAN_FRONTEND=noninteractive

# 1. Herramientas de construcción (del archivo de Ubuntu, nada externo).
paso "instalando herramientas"
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
  mmdebstrap squashfs-tools xorriso mtools dosfstools ca-certificates python3 >/dev/null

# Proxy que re-cifra HTTPS (solo en algunas redes de build): confiar en su CA
# para las descargas. La opción no se copia a la imagen.
# snapshot.ubuntu.com responde a veces 503 en un índice: reintentar.
opciones_apt=(-o "Acquire::Retries=5")
if [ -f /etc/nuxai-ca-extra.crt ]; then
  cat /etc/ssl/certs/ca-certificates.crt /etc/nuxai-ca-extra.crt >"$trabajo/ca.crt"
  opciones_apt+=(-o "Acquire::https::CAInfo=$trabajo/ca.crt")
  paso "usando un certificado adicional para descargar"
fi

# Índices de la instantánea y paquetes del espejo rápido (ver espejo-anclado.py).
if [ -n "${NUXAI_POOL_RAPIDO:-}" ]; then
  puerto=8765
  ca_espejo=()
  if [ -f "$trabajo/ca.crt" ]; then ca_espejo=("$trabajo/ca.crt"); fi
  python3 "$repo/distro/image-build/espejo-anclado.py" "$puerto" "$mirror" "$NUXAI_POOL_RAPIDO" "${ca_espejo[@]}" &
  espejo_pid=$!
  for _ in $(seq 1 50); do
    if python3 -c "import socket; socket.create_connection(('127.0.0.1', $puerto), 1)" 2>/dev/null; then break; fi
    sleep 0.2
  done
  mirror="http://127.0.0.1:$puerto"
fi

# 2. AI Gateway (#123): se compila con el cargo y rustc de Ubuntu 26.04 y las
# versiones de Cargo.lock. Rutas fijas (no las de $trabajo, que cambian en
# cada construcción) y reasignadas para que el binario no dependa de dónde se
# compiló (reproducibilidad, #63).
paso "compilando el AI Gateway"
apt-get install -y -qq --no-install-recommends cargo rustc >/dev/null
rust_tmp=/var/tmp/nuxai-rust
rm -rf "$rust_tmp"
export CARGO_HOME="$rust_tmp/cargo" CARGO_TARGET_DIR="$rust_tmp/target"
export RUSTFLAGS="--remap-path-prefix=$CARGO_HOME=/cargo --remap-path-prefix=$repo=/nuxai"
if [ -f /etc/nuxai-ca-extra.crt ]; then export CARGO_HTTP_CAINFO="$trabajo/ca.crt"; fi
cargo build --locked --release --manifest-path "$repo/Cargo.toml" -p nuxai-ai-core
gateway="$CARGO_TARGET_DIR/release/nuxai-ai-core"
# Crates que entran en el binario (y macros de compilación), para el SBOM.
cargo tree --locked --offline --manifest-path "$repo/Cargo.toml" -p nuxai-ai-core \
  -e normal,build --prefix none --format '{p}' >"$trabajo/crates.txt"
unset CARGO_HOME CARGO_TARGET_DIR RUSTFLAGS CARGO_HTTP_CAINFO

# 2b. Asistente de escritorio (ADR 0033, #182): Qt 6 de Ubuntu 26.04, sin las
# pruebas. Rutas fijas y reasignadas como el gateway (reproducibilidad, #63).
paso "compilando el asistente"
apt-get install -y -qq --no-install-recommends cmake g++ make qt6-base-dev qt6-declarative-dev >/dev/null
asis_tmp=/var/tmp/nuxai-asistente
rm -rf "$asis_tmp"
cmake -S "$repo/applications/ai-desktop" -B "$asis_tmp" -DCMAKE_BUILD_TYPE=Release -DNUXAI_PRUEBAS=OFF \
  -DCMAKE_CXX_FLAGS="-ffile-prefix-map=$repo=/nuxai -ffile-prefix-map=$asis_tmp=/asistente" >/dev/null
cmake --build "$asis_tmp" --target nuxai-asistente -j "$(nproc)" >/dev/null
asistente="$asis_tmp/nuxai-asistente"

# 3. Raíz del sistema.
mapfile -t paquetes < <(leer_lista \
  "$repo/distro/packages/base.list" \
  "$repo/distro/packages/escritorio.list" \
  "$repo/distro/image-build/live.list")
incluir="$(IFS=,; echo "${paquetes[*]}")"
paso "creando la raíz con ${#paquetes[@]} paquetes"

fuentes=(
  "deb $mirror $suite $componentes"
  "deb $mirror $suite-updates $componentes"
  "deb $mirror $suite-security $componentes"
)

aptopt_ca=(--aptopt='Acquire::Retries "5"')
if [ -f "$trabajo/ca.crt" ]; then
  aptopt_ca+=(--aptopt="Acquire::https::CAInfo \"$trabajo/ca.crt\"")
fi
# Caché opcional de paquetes entre construcciones (montada en /cache por build-iso.sh).
cache=()
if [ -d /cache ]; then
  paso "usando la caché de paquetes /cache"
  # shellcheck disable=SC2016 # $1 lo expande mmdebstrap, no este script
  cache=(--setup-hook='mkdir -p "$1"/var/cache/apt/archives/'
    --setup-hook='sync-in /cache /var/cache/apt/archives/'
    --customize-hook='sync-out /var/cache/apt/archives /cache')
fi
# NUXAI_DETALLE=1 muestra la salida de apt y dpkg (útil en el CI para ver
# en qué paquete se queda una construcción).
detalle=()
if [ "${NUXAI_DETALLE:-0}" = 1 ]; then detalle=(--verbose); fi
mmdebstrap \
  "${detalle[@]}" \
  --variant=apt \
  "${aptopt_ca[@]}" \
  "${cache[@]}" \
  --aptopt='APT::Install-Recommends "false"' \
  --include="$incluir" \
  --customize-hook="'$repo/distro/aplicar-config.sh' \"\$1\"" \
  --customize-hook="cp -a '$repo/distro/image-build/live/.' \"\$1/\"" \
  `# AI Gateway y motor bajo demanda (#123); el modelo no va en la ISO (#70).` \
  --customize-hook="'$repo/distro/ia/instalar-ia.sh' \"\$1\" '$gateway'" \
  --customize-hook="chroot \"\$1\" systemd-sysusers" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/nuxai-instalar' \"\$1/usr/sbin/nuxai-instalar\"" \
  --customize-hook="install -D -m 0755 '$asistente' \"\$1/usr/bin/nuxai-asistente\"" \
  --customize-hook="install -D -m 0644 '$repo/applications/ai-desktop/nuxai-asistente.desktop' \"\$1/usr/share/applications/nuxai-asistente.desktop\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/rollback/nuxai-rollback' \"\$1/usr/sbin/nuxai-rollback\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/nuxai-autoinstalar' \"\$1/usr/lib/nuxai/nuxai-autoinstalar\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/disco-en-uso' \"\$1/usr/lib/nuxai/disco-en-uso\"" \
  --customize-hook="install -D -m 0644 '$repo/distro/installer/nuxai-autoinstalar.service' \"\$1/etc/systemd/system/nuxai-autoinstalar.service\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/nuxai-post-instalar' \"\$1/usr/lib/nuxai/nuxai-post-instalar\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/nuxai-instalar-grafico' \"\$1/usr/lib/nuxai/nuxai-instalar-grafico\"" \
  --customize-hook="install -D -m 0755 '$repo/distro/installer/calamares-desatendido' \"\$1/usr/lib/nuxai/calamares-desatendido\"" \
  --customize-hook="install -D -m 0644 '$repo/distro/installer/nuxai-instalar.desktop' \"\$1/usr/share/applications/nuxai-instalar.desktop\"" \
  --customize-hook="mkdir -p \"\$1/etc/calamares\" && cp -a '$repo/distro/installer/calamares/.' \"\$1/etc/calamares/\"" \
  --customize-hook="chroot \"\$1\" systemctl enable nuxai-autoinstalar.service" \
  --customize-hook="chroot \"\$1\" systemctl enable nuxai-marcador-arranque.service" \
  `# La ISO se verifica con SHA256SUMS firmado (ADR 0017), no con md5sum.txt.` \
  --customize-hook="chroot \"\$1\" systemctl mask casper-md5check.service" \
  --customize-hook="chroot \"\$1\" systemctl set-default graphical.target" \
  --customize-hook="chroot \"\$1\" update-initramfs -u -k all" \
  "$suite" "$raiz" "${fuentes[@]}"

# Fuentes de APT del sistema final: el archivo normal de Ubuntu, no la instantánea.
rm -f "$raiz/etc/apt/sources.list"
cat >"$raiz/etc/apt/sources.list.d/ubuntu.sources" <<FUENTES
Types: deb
URIs: http://archive.ubuntu.com/ubuntu/
Suites: $suite $suite-updates
Components: $componentes
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg

Types: deb
URIs: http://security.ubuntu.com/ubuntu/
Suites: $suite-security
Components: $componentes
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
FUENTES

# Nada de identidad ni configuración de la máquina de build en la imagen.
rm -f "$raiz/etc/apt/apt.conf.d/99mmdebstrap"
# El contenedor de build deja su propio nombre en /etc/hostname (rompía la
# reproducibilidad, #63). casper lo cambia al arrancar según casper.conf.
echo nuxai >"$raiz/etc/hostname"
: >"$raiz/etc/machine-id"
rm -f "$raiz/var/lib/dbus/machine-id"
rm -rf "$raiz/var/lib/apt/lists/"* "$raiz/var/cache/apt/"*.bin "$raiz/var/log/"*.log

# 4. Árbol de la ISO.
paso "armando el árbol de la ISO"
mkdir -p "$iso/casper" "$iso/.disk" "$iso/boot/grub"
nucleo="$(find "$raiz/boot" -maxdepth 1 -name 'vmlinuz-*' | sort -V | tail -n1)"
initrd="$(find "$raiz/boot" -maxdepth 1 -name 'initrd.img-*' | sort -V | tail -n1)"
if [ -z "$nucleo" ] || [ -z "$initrd" ]; then
  echo "No hay núcleo o initrd en la raíz." >&2
  exit 1
fi
cp "$nucleo" "$iso/casper/vmlinuz"
cp "$initrd" "$iso/casper/initrd"

# shellcheck disable=SC2016 # formato de dpkg-query, no variables de shell
chroot "$raiz" dpkg-query -W --showformat='${Package} ${Version}\n' >"$iso/casper/filesystem.manifest"
# Suma de los tamaños de los archivos: `du` cuenta bloques de directorio que
# cambian entre construcciones según el sistema de archivos de trabajo (#63).
find "$raiz" -xdev \( -type f -o -type l \) -printf '%s\n' | awk '{t += $1} END {printf "%d\n", t}' >"$iso/casper/filesystem.size"
# SBOM SPDX de los paquetes de la imagen (ADR 0017, #63).
# Incluye el AI Gateway y sus crates (#123) y el asistente (#182), que no son
# paquetes de dpkg.
python3 "$repo/scripts/build/sbom-spdx.py" --raiz "$raiz" --nombre "nuxai-$version-amd64" \
  --gateway /usr/libexec/nuxai/nuxai-ai-core --cargo-lock "$repo/Cargo.lock" --crates "$trabajo/crates.txt" \
  --asistente /usr/bin/nuxai-asistente \
  >"$trabajo/nuxai-$version-amd64.spdx.json"
mksquashfs "$raiz" "$iso/casper/filesystem.squashfs" \
  -noappend -comp xz -xattrs -wildcards -e 'proc/*' 'sys/*' 'dev/*' 'run/*' 'tmp/*'

echo "Nuxai $version \"$suite\" - amd64 ($snapshot)" >"$iso/.disk/info"
cp "$repo/distro/image-build/grub.cfg" "$iso/boot/grub/grub.cfg"

# 5. Arranque: shim y GRUB firmados, sacados de los paquetes de la misma instantánea.
paso "preparando el arranque BIOS + UEFI"
mkdir -p "$arranque/debs" "$arranque/x"
apt_inst=(-o "Dir::Etc::SourceList=$trabajo/fuentes.list" -o "Dir::Etc::SourceParts=-"
  -o "Dir::State::Lists=$trabajo/listas" -o "Dir::Cache::Archives=$arranque/debs")
mkdir -p "$trabajo/listas/partial"
printf '%s\n' "${fuentes[@]}" >"$trabajo/fuentes.list"
apt_inst+=("${opciones_apt[@]}")
apt-get "${apt_inst[@]}" update -qq
(cd "$arranque/debs" && apt-get "${apt_inst[@]}" download \
  shim-signed grub-efi-amd64-signed grub-efi-amd64-bin grub-pc-bin grub2-common)
for deb in "$arranque/debs"/*.deb; do dpkg-deb -x "$deb" "$arranque/x"; done
x="$arranque/x"

mkdir -p "$iso/EFI/boot" "$iso/boot/grub/x86_64-efi" "$iso/boot/grub/i386-pc" "$iso/boot/grub/fonts"
cp "$x/usr/lib/shim/shimx64.efi.signed.latest" "$iso/EFI/boot/bootx64.efi"
cp "$x/usr/lib/shim/mmx64.efi" "$iso/EFI/boot/mmx64.efi"
cp "$x/usr/lib/grub/x86_64-efi-signed/gcdx64.efi.signed" "$iso/EFI/boot/grubx64.efi"
cp "$x/usr/lib/grub/x86_64-efi/"*.mod "$x/usr/lib/grub/x86_64-efi/"*.lst "$iso/boot/grub/x86_64-efi/"
cp "$x/usr/lib/grub/i386-pc/"*.mod "$x/usr/lib/grub/i386-pc/"*.lst "$x/usr/lib/grub/i386-pc/"*.o \
  "$x/usr/lib/grub/i386-pc/eltorito.img" "$iso/boot/grub/i386-pc/"
cp "$x/usr/share/grub/unicode.pf2" "$iso/boot/grub/fonts/"

# Imagen FAT de la partición EFI (El Torito UEFI y arranque desde USB).
esp="$arranque/efi.img"
tam_kb=$(($(du -s --apparent-size --block-size=1024 "$iso/EFI" | cut -f1) + 1024))
mkfs.msdos -n ESP -C -v "$esp" "$tam_kb" >/dev/null
mcopy -s -i "$esp" "$iso/EFI" ::/.

# Sumas del contenido de la ISO.
(cd "$iso" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum >"$trabajo/SHA256SUMS")
mv "$trabajo/SHA256SUMS" "$iso/SHA256SUMS"

# Fecha fija para los archivos del árbol de la ISO: xorriso guarda la fecha de
# cada archivo (Rock Ridge) y cp las deja con la hora del build (#63).
find "$iso" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +

# 6. ISO híbrida (mismas opciones que el isobuilder de livecd-rootfs de Ubuntu 26.04).
nombre="nuxai-$version-amd64.iso"
paso "escribiendo $nombre"
xorriso -as mkisofs -r -iso-level 3 -J -joliet-long -l \
  -V "Nuxai $version amd64" \
  --modification-date="$(date -u -d "@$SOURCE_DATE_EPOCH" +%Y%m%d%H%M%S00)" \
  -b boot/grub/i386-pc/eltorito.img -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
  --grub2-mbr "$x/usr/lib/grub/i386-pc/boot_hybrid.img" \
  -append_partition 2 0xef "$esp" -appended_part_as_gpt \
  --mbr-force-bootable \
  -eltorito-alt-boot -e --interval:appended_partition_2:all:: -no-emul-boot \
  -partition_offset 16 \
  "$iso" -o "$salida/$nombre"

suma="$(cd "$salida" && sha256sum "$nombre")"
echo "$suma" >"$salida/$nombre.sha256"
cp "$iso/casper/filesystem.manifest" "$salida/nuxai-$version-amd64.manifest"
cp "$trabajo/nuxai-$version-amd64.spdx.json" "$salida/"
paso "listo: $salida/$nombre ($(du -h "$salida/$nombre" | cut -f1))"
cat "$salida/$nombre.sha256"
