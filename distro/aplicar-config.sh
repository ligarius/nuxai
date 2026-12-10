#!/usr/bin/env bash
# Copia la configuración de sistema de Nuxai sobre una raíz de sistema de
# archivos. Cada carpeta distro/<componente>/etc se copia a <raíz>/etc y
# cada distro/<componente>/usr/share a <raíz>/usr/share (marca, temas).
# Lo usan la prueba de sesión, la VM de desarrollo y, más adelante, la ISO.
#
# Uso: distro/aplicar-config.sh <raíz>     por ejemplo: distro/aplicar-config.sh /
set -euo pipefail

if [ "$#" -ne 1 ] || [ ! -d "$1" ]; then
  echo "Uso: $0 <raíz>" >&2
  exit 2
fi
destino="$1"
origen="$(cd "$(dirname "$0")" && pwd)"

for dir in "$origen"/*/etc "$origen"/*/usr/share; do
  [ -d "$dir" ] || continue
  prefijo="${dir#"$origen"/*/}"   # etc o usr/share
  # Solo archivos normales, propiedad de root y legibles por todos (0644).
  while IFS= read -r -d '' archivo; do
    relativo="${archivo#"$dir"/}"
    install -D -m 0644 -o root -g root "$archivo" "$destino/$prefijo/$relativo"
    echo "[aplicar-config] /$prefijo/$relativo"
  done < <(find "$dir" -type f -print0)
done
