#!/usr/bin/env bash
# Prueba del paso de casper que prepara el escritorio del usuario live (#217):
# distro/image-build/live/usr/share/initramfs-tools/scripts/casper-bottom/26nuxai_escritorio
#   1. corre después de 25adduser (que crea la carpeta personal);
#   2. deja "Instalar Nuxai" en ~/Desktop como enlace (Type=Link) al lanzador
#      de /usr/share/applications: pcmanfm-qt lo abre sin pedir confianza
#      (un .desktop copiado tal cual sale con "!" y pregunta "Execute file");
#   3. el archivo es del usuario live aunque el paso corre como root y sin stat
#      (el busybox del initramfs no lo trae);
#   4. labwc usa el teclado que casper dejó en /etc/default/keyboard.
# Corre el script sobre una raíz falsa (sin initramfs).
# Uso: tests/unit/casper-escritorio.sh
set -euo pipefail

raiz_repo="$(cd "$(dirname "$0")/../.." && pwd)"
paso="$raiz_repo/distro/image-build/live/usr/share/initramfs-tools/scripts/casper-bottom/26nuxai_escritorio"
fallos=0
ok()    { echo "[casper-escritorio] OK: $*"; }
falla() { echo "[casper-escritorio] FALLA: $*"; fallos=$((fallos + 1)); }

[ -x "$paso" ] || { falla "no existe o no es ejecutable: $paso"; exit 1; }
if [ "$("$paso" prereqs)" = 25adduser ]; then ok "corre después de 25adduser"; else falla "prereqs no es 25adduser"; fi

t="$(mktemp -d)"; trap 'rm -rf "$t" 2>/dev/null || sudo rm -rf "$t"' EXIT
r="$t/root"
yo=nuxai-live
uid=4242  # usuario live de la raíz falsa, distinto de quien corre la prueba
mkdir -p "$r/usr/share/applications" "$r/etc/default" "$r/home/$yo/.config/labwc" "$t/scripts" "$t/bin"
printf '%s:x:%s:%s:Nuxai live:/home/%s:/bin/bash\n' "$yo" "$uid" "$uid" "$yo" >"$r/etc/passwd"
# El busybox del initramfs de casper no trae stat: el paso no puede usarlo.
printf '#!/bin/sh\necho "stat: not found" >&2\nexit 127\n' >"$t/bin/stat"
chmod +x "$t/bin/stat"
cp "$raiz_repo/distro/installer/nuxai-instalar.desktop" "$r/usr/share/applications/"
printf 'XKBMODEL="pc105"\nXKBLAYOUT="latam"\nXKBVARIANT=""\nXKBOPTIONS=""\n' >"$r/etc/default/keyboard"
printf '# entorno de labwc\nXCURSOR_THEME=whiteglass\n' >"$r/home/$yo/.config/labwc/environment"
if [ "$(id -u)" -eq 0 ]; then chown -R "$uid:$uid" "$r/home/$yo"; else sudo chown -R "$uid:$uid" "$r/home/$yo"; fi
printf 'log_begin_msg() { :; }\nlog_end_msg() { :; }\n' >"$t/scripts/casper-functions"

# Como en el initramfs: el paso corre como root (sudo si hace falta).
como_root=()
[ "$(id -u)" -eq 0 ] || como_root=(sudo)
"${como_root[@]}" env PATH="$t/bin:$PATH" USERNAME="$yo" NUXAI_RAIZ="$r" \
  NUXAI_CASPER_FUNCIONES="$t/scripts/casper-functions" "$paso"

icono="$r/home/$yo/Desktop/nuxai-instalar.desktop"
if [ -f "$icono" ] && grep -qx 'Type=Link' "$icono" \
    && grep -qx 'URL=/usr/share/applications/nuxai-instalar.desktop' "$icono" \
    && grep -qx 'Name=Instalar Nuxai' "$icono"; then
  ok "icono del instalador en el escritorio, enlace a /usr/share/applications"
else
  falla "falta el icono del instalador como Type=Link: $(cat "$icono" 2>/dev/null || echo 'sin archivo')"
fi
if [ "$(stat -c %u:%g "$icono" 2>/dev/null)" = "$uid:$uid" ] && [ "$(stat -c %u "$r/home/$yo/Desktop")" = "$uid" ]; then ok "el icono es del usuario live"; else falla "el icono no es de $yo"; fi
if grep -qx 'XKB_DEFAULT_LAYOUT=latam' "$r/home/$yo/.config/labwc/environment"; then
  ok "labwc usa el teclado latam de /etc/default/keyboard"
  if [ "$(stat -c %u "$r/home/$yo/.config/labwc/environment")" = "$uid" ] \
      && grep -qx 'XCURSOR_THEME=whiteglass' "$r/home/$yo/.config/labwc/environment"; then
    ok "el environment de labwc sigue siendo del usuario y conserva sus líneas"
  else
    falla "el environment de labwc cambió de dueño o perdió líneas"
  fi
else
  falla "labwc no recibe XKB_DEFAULT_LAYOUT: $(grep XKB "$r/home/$yo/.config/labwc/environment" || echo 'sin línea')"
fi
# Repetir el paso no duplica la línea del teclado.
"${como_root[@]}" env USERNAME="$yo" NUXAI_RAIZ="$r" NUXAI_CASPER_FUNCIONES="$t/scripts/casper-functions" "$paso"
n="$(grep -c '^XKB_DEFAULT_LAYOUT=' "$r/home/$yo/.config/labwc/environment" || true)"
if [ "$n" = 1 ]; then ok "el teclado se escribe una sola vez"; else falla "XKB_DEFAULT_LAYOUT aparece $n veces"; fi

[ "$fallos" -eq 0 ] && echo "[casper-escritorio] todo correcto" || exit 1
