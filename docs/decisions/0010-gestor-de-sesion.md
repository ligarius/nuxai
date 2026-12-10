# ADR 0010: Gestor de sesión

- Estado: aceptado (2026-12-10, Liga)
- Fecha: 2026-12-10
- Issue: #30

## Contexto

Nuxai necesita una pantalla de inicio de sesión que arranque la sesión "LXQt (Wayland)" (`startlxqtwayland`, ver [escritorio base](../development/escritorio-base.md)). Restricciones:

- Wayland: el escritorio no usa X11 (ADR 0002). Lo ideal es que tampoco lo use la pantalla de inicio.
- Seguridad primero (ADR 0005): la interfaz que el usuario ve antes de iniciar sesión no debe correr como root.
- Liviano: la pantalla de inicio no debe quedarse en memoria después de entrar.
- Solo paquetes de Ubuntu 26.04 (ADR 0006).

Opciones disponibles en Ubuntu 26.04 (comprobado el 2026-12-10 en `ubuntu:26.04` con `apt-cache policy`):

| Paquete | Versión | Greeter en | Usuario del greeter |
|---|---|---|---|
| `sddm` | 0.21.0+git20250502.4fe234b-2ubuntu3 | X11 por defecto; Wayland "experimental" | `sddm` |
| `greetd` + `gtkgreet` | 0.10.3-5 + 0.8-2 | Wayland (dentro de un compositor) | `_greetd` |
| `greetd` + `tuigreet` | 0.10.3-5 + 0.9.1-6 | Consola de texto | `_greetd` |
| `lightdm` + `slick-greeter` | 1.32.0-6ubuntu4 + 2.2.5-1 | X11 | `lightdm` |

Datos de SDDM tomados de `sddm --example-config` del paquete de Ubuntu: `DisplayServer` admite `x11`, `x11-user` y `wayland` ("Wayland support is experimental"), por defecto `x11`; con `wayland`, `[Wayland] CompositorCommand` vale por defecto `weston --shell=kiosk`. Datos de greetd tomados de `/etc/greetd/config.toml` del paquete: el greeter corre como `_greetd`.

## Decisión

**SDDM con el greeter en Wayland, usando labwc como compositor del greeter** (`DisplayServer=wayland`, `CompositorCommand=labwc`), sin servidor X en la pantalla de inicio.

- Configuración en `distro/sddm/etc/sddm.conf.d/10-nuxai.conf`, aplicada con `distro/aplicar-config.sh`, con la sesión por defecto `lxqt-wayland.desktop`.
- Se implementa y se prueba en la VM de desarrollo (#2). Esa prueba es la condición para aceptar este ADR (primer resultado en Consecuencias): si el greeter no arranca de forma estable con labwc, se prueba `weston --shell=kiosk` (el valor por defecto de SDDM, añade el paquete `weston`) y, si tampoco, se pasa a la alternativa 1 (greetd) con un ADR que reemplace a este.
- Tema visual del greeter: Sprint 2.

## Consecuencias

- Es lo que usan LXQt y Lubuntu (`lubuntu-default-settings` trae `/etc/sddm.conf.d/`), con temas en QML y soporte de Qt: encaja con el resto del escritorio.
- Un solo compositor (labwc) para la pantalla de inicio y la sesión: menos paquetes y menos superficie.
- Riesgo: el modo Wayland de SDDM está marcado como experimental y `CompositorCommand=labwc` no está documentado por SDDM ni por labwc.
- Prueba (2026-12-10): `scripts/setup/create-dev-vm.sh --prueba` (#2), en emulación TCG sin KVM, arrancó el greeter de SDDM con labwc como usuario `sddm` y sin Xorg, y la sesión LXQt en Wayland con inicio automático. Falta probarlo con KVM, con teclado y ratón reales y en hardware.
- Comportamiento observado: si la sesión se cierra con `loginctl terminate-session`, SDDM 0.21 lo registra como fallo de `sddm-helper` y no vuelve a mostrar el greeter. Hay que comprobar en el Sprint 2 que cerrar sesión desde LXQt (`lxqt-leave --logout`) sí vuelve a la pantalla de inicio.
- Seguridad: el demonio `sddm` corre como root (necesita PAM y crear la sesión); el greeter corre como el usuario `sddm`. Sin X11 no hay un servidor X como root en la pantalla de inicio.
- SDDM está en universe: los parches de seguridad dependen de Ubuntu Pro (ESM Apps) o de reconstruirlo en el APT de Nuxai, igual que el resto del escritorio (ADR 0006).
- RAM: el greeter y su compositor terminan al iniciar sesión.

## Alternativas consideradas

1. **greetd + gtkgreet dentro de labwc o cage.** greetd es mínimo y el greeter corre como `_greetd`, que es lo mejor en seguridad. Se descarta como primera opción porque gtkgreet es GTK en un escritorio Qt, tiene menos funciones (sin elegir usuario de una lista, sin teclado en pantalla) y hay que escribir y mantener la configuración del compositor del greeter. Queda como plan B.
2. **SDDM con greeter en X11** (lo que hace Lubuntu). Es lo más probado, pero instala Xorg y arranca un servidor X como root solo para la pantalla de inicio, lo que contradice el objetivo de no usar X11.
3. **LightDM + slick-greeter.** Solo X11 y greeter GTK. Descartado por las mismas razones.
4. **greetd + tuigreet (texto).** Muy liviano pero no es una experiencia de escritorio para usuarios no técnicos. Útil como modo de recuperación.
