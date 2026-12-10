# Matriz de validación del escritorio (S2-01)

Issue #3. Comprueba si LXQt 2.3 + labwc + Wayland sobre Ubuntu 26.04 sirve como base de Nuxai. Cada fila dice qué se probó, cómo y dónde. Una fila sin probar lo dice; no se da nada por bueno sin haberlo ejecutado.

## Entornos

| Id | Entorno | Detalle |
| --- | --- | --- |
| CI | Contenedor `ubuntu:26.04` en GitHub Actions | labwc con backend headless y render por software (pixman). Lo corre `tests/integration/sesion-wayland-headless.sh` en cada PR. |
| VM | QEMU 8.2 sin KVM (TCG), q35, OVMF con Secure Boot, `virtio-vga`, `intel-hda`, 4 CPU, 4 GB | VM de `scripts/setup/create-dev-vm.sh`, 2026-12-10. |
| HW | Equipo x86-64 real | Pendiente: sin acceso a hardware en este sprint. |

## Resultados

OK = funciona. Parcial = funciona con limitaciones. Falla = no funciona. Sin probar = no se ejecutó.

| Prueba | CI | VM | HW | Cómo se probó y notas |
| --- | --- | --- | --- | --- |
| Arranque hasta la pantalla de inicio | — | OK | Sin probar | SDDM con greeter en Wayland (labwc como usuario `sddm`, sin Xorg). Primer arranque e instalación del escritorio: ~15 min en TCG. |
| Inicio de sesión | OK | OK | Sin probar | Sesión de logind de tipo `wayland`; labwc, lxqt-session y lxqt-panel como el usuario. |
| Cierre de sesión | — | OK | Sin probar | Método `logout` de `org.lxqt.session`: vuelve el greeter (#38). `loginctl terminate-session` no sirve con SDDM 0.21. |
| Resolución | — | OK | Sin probar | `wlr-randr --mode 1920x1080` y vuelta a 1280x800 sin cerrar la sesión. |
| HiDPI / escalado | — | OK | Sin probar | `wlr-randr --scale 2`: el panel sigue en marcha. No se revisó a ojo cada app. |
| Varios monitores | — | Sin probar | Sin probar | La VM tiene una sola salida. `kanshi` está en el archivo de Ubuntu para perfiles de salidas. |
| Audio | — | OK | Sin probar | PipeWire + WirePlumber: con `intel-hda` aparece la salida y la entrada, cambia el volumen con `wpctl`, y el applet de volumen del panel está conectado. No se escuchó sonido (sin altavoces en la VM). |
| Wi-Fi | — | Sin probar | Sin probar | NetworkManager activo; la VM no tiene Wi-Fi. |
| Bluetooth | — | Sin probar | Sin probar | No hay pila Bluetooth instalada (BlueZ no está en las listas). |
| Suspensión y reanudación | — | Falla | Sin probar | `systemctl suspend` suspende, pero tras `system_wakeup` la VM no vuelve (pantalla "Display output is not active", CPU al 100 %). Puede ser de QEMU con OVMF y no del escritorio: hay que probarlo en hardware. |
| Bloqueo de sesión | OK | Parcial | Sin probar | `lxqt-leave --lockscreen` y Súper+L arrancan swaylock (#37). swayidle bloquea a los 5 min y antes de suspender; el disparo por tiempo real no se esperó. Desbloquear con contraseña no se probó. |
| Portales: selector de archivos | — | OK | Sin probar | `org.freedesktop.portal.FileChooser` v4 (portal de LXQt). |
| Portales: compartir pantalla | — | OK | Sin probar | `org.freedesktop.portal.ScreenCast` v5 (portal wlr). No se probó una llamada real desde un navegador. |
| Portales: captura | OK | Falla | Sin probar | En la VM (antes de #41) no había `org.freedesktop.portal.Screenshot`: xdg-desktop-portal 1.21 exige un portal Access y ni LXQt ni wlr lo traen. Con #41 (portal gtk para Access, wlr para la captura) la interfaz existe en CI; falta repetir en la VM y hacer una captura real por portal. |
| Portales: preferencias (modo oscuro) | OK | Falla | Sin probar | Igual: faltaba `org.freedesktop.portal.Settings` en la VM; con #41 lo da el portal gtk. Que siga al tema de LXQt no está resuelto (lee la configuración de GNOME). |
| Capturas de pantalla | OK | OK | Sin probar | `grim` (wlr-screencopy) en CI; Impr Pant lanza screengrab. |
| Atajos globales | Parcial | — | Sin probar | Todos los programas que lanzan los atajos de `rc.xml` de labwc están instalados (#37). No se pulsaron teclas de verdad. |
| Portapapeles | OK | — | Sin probar | `wl-copy`/`wl-paste` de ida y vuelta en la sesión (#37). |
| Notificaciones | OK | — | Sin probar | lxqt-notificationd responde en `org.freedesktop.Notifications`. |
| Gestor de archivos | — | OK | Sin probar | pcmanfm-qt corre en la sesión (dibuja el escritorio). |
| Compatibilidad en VMs | — | Parcial | — | Cursor por software en VM (lo pone `startlxqtwayland`), sin aceleración 3D con `virtio-vga`; la suspensión falla (ver arriba). |
| Memoria en reposo | — | OK | Sin probar | 512 MB usados por todo el sistema con la sesión abierta. Mayores consumidores: labwc 144 MB, pcmanfm-qt 58 MB, lxqt-panel 48 MB. |
| Sesión prolongada | — | Sin probar | Sin probar | Criterio del Sprint 2. Requiere varias horas de uso; pendiente. |

## Limitaciones conocidas

1. **Portales de captura y de preferencias.** Faltaban; #41 agrega xdg-desktop-portal-gtk para Access y Settings. El modo oscuro por portal sale de la configuración de GNOME (gsettings), no del tema de LXQt.
2. **Cualquier app Wayland puede capturar la pantalla.** labwc ofrece wlr-screencopy a todos los clientes, sin pedir permiso. Es una limitación de wlroots, no de Nuxai, y pesa en el modelo de amenazas cuando lleguen los agentes (Fase 3).
3. **lxqt-powermanagement apagaba el monitor con `xset`**, que es de X11. Desde #41 usa `wlopm`.
4. **Suspensión no verificada.** Falla en la VM; sin hardware no se sabe si es del escritorio.
5. **Sin Bluetooth** hasta que se agregue BlueZ y un applet.

## Decisión

Con lo probado, la plataforma es viable: los fallos encontrados son de integración (portales, gestión de energía), no de LXQt ni de labwc, y tienen arreglos conocidos. Falta repetir la matriz en hardware real antes de cerrar el Sprint 2.
