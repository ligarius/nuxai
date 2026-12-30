#!/usr/bin/env bash
# Prueba del menú de arranque de la ISO (distro/image-build/grub.cfg, #217).
#   1. grub-script-check acepta grub.cfg (GRUB 2 de Ubuntu 26.04).
#   2. Si algún texto del menú no es ASCII (tildes), grub.cfg carga la fuente
#      unicode y pasa a la terminal gráfica (gfxterm): en la terminal de texto
#      del firmware GRUB pinta "gr?ficos".
#   3. construir-iso.sh copia la fuente a /boot/grub/fonts/unicode.pf2.
#   4. El arranque live va en español de Chile con teclado latinoamericano,
#      como el instalador de texto (nuxai-instalar: IDIOMA=es_CL.UTF-8).
# Uso: tests/unit/grub-menu.sh
set -euo pipefail

raiz="$(cd "$(dirname "$0")/../.." && pwd)"
cfg="$raiz/distro/image-build/grub.cfg"
fallos=0
ok()    { echo "[grub] OK: $*"; }
falla() { echo "[grub] FALLA: $*"; fallos=$((fallos + 1)); }

if command -v grub-script-check >/dev/null 2>&1; then
  if grub-script-check "$cfg"; then ok "grub-script-check acepta grub.cfg"; else falla "grub-script-check rechaza grub.cfg"; fi
else
  echo "[grub] (sin grub-script-check: se salta la comprobación de sintaxis)"
fi

if grep -qP '[^\x00-\x7F]' <<<"$(grep -P '^\s*menuentry\s' "$cfg")"; then
  if grep -qP '^\s*if loadfont unicode' "$cfg" && grep -qP '^\s*terminal_output gfxterm' "$cfg"; then
    ok "el menú tiene tildes y usa la fuente unicode en gfxterm"
  else
    falla "el menú tiene tildes pero no pasa a gfxterm con la fuente unicode (sale '?')"
  fi
fi

# shellcheck disable=SC2016 # se busca el texto literal del script
if grep -q 'unicode.pf2" "$iso/boot/grub/fonts/' "$raiz/distro/image-build/construir-iso.sh"; then
  ok "la ISO lleva boot/grub/fonts/unicode.pf2"
else
  falla "construir-iso.sh no copia unicode.pf2 a boot/grub/fonts"
fi

entradas="$(grep -cP '^\s*linux\s+/casper/vmlinuz' "$cfg" || true)"
con_idioma="$(grep -P '^\s*linux\s+/casper/vmlinuz' "$cfg" | grep -c 'locale=es_CL.UTF-8 keyboard-configuration/layoutcode=latam' || true)"
if [ "$entradas" -gt 0 ] && [ "$entradas" = "$con_idioma" ]; then
  ok "las $entradas entradas live arrancan en es_CL con teclado latam"
else
  falla "solo $con_idioma de $entradas entradas live fijan locale=es_CL.UTF-8 y teclado latam"
fi

[ "$fallos" -eq 0 ] && echo "[grub] todo correcto" || exit 1
