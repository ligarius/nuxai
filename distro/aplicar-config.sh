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

# Tema de LXQt "nuxai-noche" (#217): se deriva del tema "dark" de lxqt-themes
# cambiando sus rojos y su negro por la paleta Noche (la misma de lxqt.conf y
# del tema de SDDM). Así no se copia al repo la hoja de estilo entera.
oscuro="$destino/usr/share/lxqt/themes/dark"
noche="$destino/usr/share/lxqt/themes/nuxai-noche"
if [ -d "$oscuro" ]; then
  rm -rf "$noche"
  cp -a "$oscuro" "$noche"
  find "$noche" -name '*.qss' -exec sed -i \
    -e 's/#960d12\|#960f11/#1A2A40/gI' \
    -e 's/#810b0f\|#880c10\|#870e10/#26344D/gI' \
    -e 's/#640b0c/#134E4A/gI' \
    -e 's/#500709\|#50080a\|#780d0f/#131C2E/gI' \
    -e 's/#d21518/#2DD4BF/gI' \
    -e 's/rgba(0, 0, 0, 80%)/rgba(11, 18, 32, 95%)/g' \
    -e 's/background: black;/background: #0B1220;/g' {} +
  echo "[aplicar-config] /usr/share/lxqt/themes/nuxai-noche (derivado de dark)"
fi
