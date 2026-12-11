#!/usr/bin/env bash
# Prueba de reproducibilidad de la ISO (issue #63, ADR 0017).
#
# Construye la ISO dos veces desde el mismo commit y compara las sumas SHA-256.
# Si difieren, lista qué cambia: archivos del árbol de la ISO y, dentro de
# casper/filesystem.squashfs, archivos con contenido, permisos, dueño o fecha
# distintos. El análisis corre en un contenedor ubuntu:26.04.
#
# Uso:
#   tests/installation/reproducibilidad.sh            # construye dos veces
#   tests/installation/reproducibilidad.sh a.iso b.iso  # solo compara
# Las variables de scripts/build/build-iso.sh (NUXAI_MIRROR, NUXAI_CACHE...)
# se respetan. Resultado en out/reproducibilidad/.
set -euo pipefail

cd "$(dirname "$0")/../.."
trabajo="out/reproducibilidad"

if [ "$#" = 2 ]; then
  iso1="$1"
  iso2="$2"
elif [ "$#" = 0 ]; then
  rm -rf "$trabajo"
  mkdir -p "$trabajo/1" "$trabajo/2"
  for n in 1 2; do
    echo "== Construcción $n"
    rm -f out/nuxai-*-amd64.iso
    scripts/build/build-iso.sh
    mv out/nuxai-*-amd64.iso "$trabajo/$n/"
    cp out/nuxai-*-amd64.manifest "$trabajo/$n/"
  done
  iso1="$(ls "$trabajo"/1/*.iso)"
  iso2="$(ls "$trabajo"/2/*.iso)"
else
  echo "Uso: $0 [iso1 iso2]" >&2
  exit 2
fi

suma1="$(sha256sum "$iso1" | cut -d' ' -f1)"
suma2="$(sha256sum "$iso2" | cut -d' ' -f1)"
echo "$suma1  $iso1"
echo "$suma2  $iso2"
if [ "$suma1" = "$suma2" ]; then
  echo "OK: las dos construcciones dan la misma ISO ($suma1)"
  exit 0
fi

echo "== Las sumas difieren; buscando qué cambia"
motor="${NUXAI_MOTOR:-}"
for m in podman docker; do
  [ -n "$motor" ] && break
  if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
done
[ -n "$motor" ] || { echo "Hace falta podman o docker para el análisis." >&2; exit 1; }
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

d1="$(cd "$(dirname "$iso1")" && pwd)"
d2="$(cd "$(dirname "$iso2")" && pwd)"
# shellcheck disable=SC2016 # el guion corre dentro del contenedor
"${sudo_cmd[@]}" "$motor" run --rm -v "$d1:/a:ro" -v "$d2:/b:ro" \
  -e ISO1="$(basename "$iso1")" -e ISO2="$(basename "$iso2")" \
  "${NUXAI_IMAGEN:-ubuntu:26.04}" bash -euo pipefail -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq >/dev/null
  apt-get install -y -qq --no-install-recommends xorriso squashfs-tools >/dev/null
  t=$(mktemp -d)
  xorriso -osirrox on -indev "/a/$ISO1" -extract / "$t/x1" >/dev/null 2>&1
  xorriso -osirrox on -indev "/b/$ISO2" -extract / "$t/x2" >/dev/null 2>&1
  sumas() { (cd "$1" && find . -type f -exec sha256sum {} + | sort -k2); }
  meta() { (cd "$1" && find . -printf "%p %m %u %g %T@ %s %l\n" | sort); }
  echo "-- Archivos distintos en el árbol de la ISO:"
  diff <(sumas "$t/x1") <(sumas "$t/x2") | sed -n "s/^< [0-9a-f]*  //p" || true
  if ! cmp -s "$t/x1/casper/filesystem.squashfs" "$t/x2/casper/filesystem.squashfs"; then
    unsquashfs -q -d "$t/r1" "$t/x1/casper/filesystem.squashfs" >/dev/null
    unsquashfs -q -d "$t/r2" "$t/x2/casper/filesystem.squashfs" >/dev/null
    echo "-- Archivos con contenido distinto dentro de filesystem.squashfs:"
    diff <(sumas "$t/r1") <(sumas "$t/r2") | sed -n "s/^< [0-9a-f]*  //p" || true
    echo "-- Archivos con metadatos distintos (ruta modo dueño grupo fecha tamaño enlace):"
    diff <(meta "$t/r1") <(meta "$t/r2") | grep "^[<>]" | head -n 100 || true
  fi
  if [ -z "$(diff <(sumas "$t/x1") <(sumas "$t/x2"))" ]; then
    echo "-- Los archivos son iguales: la diferencia está en la estructura de la ISO (xorriso, partición EFI)."
  fi
'
echo "FALLO: las dos construcciones no dan la misma ISO" >&2
exit 1
