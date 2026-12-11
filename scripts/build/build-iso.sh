#!/usr/bin/env bash
# Construye la ISO de Nuxai en out/ (método del ADR 0007, issue #5).
#
# Uso: scripts/build/build-iso.sh
#
# Corre la construcción dentro de un contenedor ubuntu:26.04 (podman o docker),
# así no depende del sistema del host. El contenedor necesita --privileged
# porque mmdebstrap monta /proc y /dev dentro de la raíz que construye.
#
# Variables (se pasan al contenedor):
#   NUXAI_SNAPSHOT  instantánea del archivo de Ubuntu (por defecto la fijada en construir-iso.sh)
#   NUXAI_VERSION   versión en el nombre de la ISO
#   NUXAI_MOTOR     podman o docker (por defecto el primero que encuentre)
#   NUXAI_IMAGEN    imagen del contenedor (por defecto ubuntu:26.04)
#   NUXAI_CACHE     carpeta donde guardar los .deb descargados para la próxima
#                   construcción (por ejemplo out/cache-apt); por defecto no se guardan
#   NUXAI_CA_EXTRA  certificado PEM adicional en el que confiar al descargar
#                   (solo para redes con un proxy que re-cifra HTTPS; no entra en la ISO)
#
# Resultado: out/nuxai-<versión>-amd64.iso, su .sha256 y la lista de paquetes (.manifest).
set -euo pipefail

cd "$(dirname "$0")/../.."
repo="$(pwd)"
mkdir -p out

motor="${NUXAI_MOTOR:-}"
if [ -z "$motor" ]; then
  for m in podman docker; do
    if command -v "$m" >/dev/null 2>&1; then motor="$m"; break; fi
  done
fi
if [ -z "$motor" ]; then
  echo "Hace falta podman o docker para construir la ISO." >&2
  exit 1
fi

imagen="${NUXAI_IMAGEN:-ubuntu:26.04}"
sudo_cmd=()
if [ "$motor" = docker ] && ! docker info >/dev/null 2>&1; then sudo_cmd=(sudo); fi

extra=()
if [ -n "${NUXAI_CA_EXTRA:-}" ]; then
  extra=(-v "$(realpath "$NUXAI_CA_EXTRA"):/etc/nuxai-ca-extra.crt:ro")
fi

if [ -n "${NUXAI_CACHE:-}" ]; then
  mkdir -p "$NUXAI_CACHE"
  extra+=(-v "$(realpath "$NUXAI_CACHE"):/cache")
fi

echo "Construyendo la ISO con $motor ($imagen)..."
"${sudo_cmd[@]}" "$motor" run --rm --privileged \
  -e NUXAI_SNAPSHOT -e NUXAI_VERSION -e NUXAI_MIRROR -e NUXAI_POOL_RAPIDO -e NUXAI_DETALLE \
  "${extra[@]}" -v "$repo:/nuxai:ro" -v "$repo/out:/salida" \
  "$imagen" /nuxai/distro/image-build/construir-iso.sh /nuxai /salida
