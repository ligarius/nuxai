# Configuración de labwc de Nuxai

`startlxqtwayland` copia `/usr/share/lxqt/wayland/labwc/` a `~/.config/labwc/` solo si esa carpeta no existe. Nuxai pone su versión en `/etc/skel/.config/labwc/`, así que cada usuario nuevo la recibe al crearse su cuenta y el script no la sobrescribe.

| Archivo | Origen | Cambios de Nuxai |
| --- | --- | --- |
| `rc.xml` | lxqt-wayland-session 0.3.1 | tema `Vent-dark`, iconos `Papirus-Dark` y Súper+W para pausar el fondo animado |
| `menu.xml` | lxqt-wayland-session 0.3.1 | ninguno |
| `environment` | lxqt-wayland-session 0.3.1 | ninguno |
| `themerc-override` | lxqt-wayland-session 0.3.1 | colores del tema "Noche" |
| `autostart` | lxqt-wayland-session 0.3.1 | fondo de Nuxai (`nuxai-fondo`, ver `distro/fondo/README.md`); bloqueo por inactividad y antes de suspender |

Los usuarios que ya existían conservan su `~/.config/labwc/`. Para tomar la versión nueva: `cp -r /etc/skel/.config/labwc ~/.config/`.

Atajos principales (de `rc.xml`): Súper+Intro terminal, Súper+P archivos, Súper+F editor, Impr Pant captura, Súper+L bloquear, Alt+F1 menú, Alt+F2 ejecutar, Súper+flechas ajustar ventanas.
