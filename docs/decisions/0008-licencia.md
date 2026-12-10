# ADR 0008: GPL-3.0 como licencia del núcleo

- Estado: aceptado
- Fecha: 2026-12-10
- Issue: #9

## Contexto

Hace falta fijar la licencia antes de aceptar contribuciones externas. El modelo de producto es Community (núcleo abierto) + Pro + Enterprise, y la contribución se acepta con el Developer Certificate of Origin (`git commit -s`), sin CLA. Las opciones de la issue eran GPL-3.0, Apache-2.0 y MPL-2.0.

## Decisión

Todo el código y la documentación de este repositorio se publican bajo la **GNU General Public License v3.0** (SPDX: `GPL-3.0-only`). El texto completo está en [`LICENSE`](../../LICENSE), copiado de `/usr/share/common-licenses/GPL-3` de Ubuntu 26.04 (SHA-256 `3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986`).

Las contribuciones se aceptan bajo la misma licencia con DCO (`Signed-off-by`), sin CLA.

## Compatibilidad con las dependencias principales

Comprobado en el archivo de licencia o en la cabecera SPDX de cada proyecto el 2026-12-10:

| Componente | Licencia | Relación con Nuxai | Compatible |
|---|---|---|---|
| llama.cpp | MIT ([LICENSE](https://github.com/ggml-org/llama.cpp/blob/master/LICENSE)) | Se integra o se usa como proceso | Sí: MIT se puede incluir en una obra GPL-3.0 |
| Ollama | MIT ([LICENSE](https://github.com/ollama/ollama/blob/main/LICENSE)) | Proceso separado, por su API | Sí |
| labwc | GPL-2.0-only (`SPDX-License-Identifier` en `src/main.c`) | Programa separado: se empaqueta, no se enlaza | Sí como agregado. No se puede copiar código de labwc en código GPL-3.0; parches a labwc se publican como GPL-2.0-only |
| LXQt (p. ej. `lxqt-session`) | LGPL-2.1 ([LICENSE](https://github.com/lxqt/lxqt-session/blob/master/LICENSE)) | Programas separados; Qt/LXQt se pueden enlazar | Sí |
| Ubuntu | Paquetes con licencias diversas | La distro agrega paquetes; cada uno mantiene la suya | Sí como agregado (GPL-3.0, sección 5) |

Licencias de componentes que aún no están en el repositorio (Tauri, crates, paquetes de Python o npm) se revisan al añadir cada dependencia, como ya exige el PR.

## Consecuencias

- Quien distribuya Nuxai o una versión modificada debe publicar el código fuente bajo GPL-3.0. Protege el núcleo frente a forks cerrados.
- **Pro y Enterprise**: como se acepta código con DCO y sin CLA, el proyecto no puede reutilizar contribuciones externas bajo otra licencia. Las partes de pago tienen que ser:
  - servicios (soporte, actualizaciones gestionadas, hosting), o
  - programas separados que hablan con el núcleo por interfaces públicas (API del AI Gateway, D-Bus, sockets) sin incluir ni enlazar código GPL-3.0 de terceros.
  Qué entra en cada plan se decide en la Fase 6, con un ADR propio.
- La GPL-3.0 incluye licencia de patentes y la obligación de entregar la información de instalación en dispositivos de consumo (sección 6), compatible con Secure Boot porque el usuario puede inscribir sus propias claves.
- Nuevos archivos de código llevan la cabecera `SPDX-License-Identifier: GPL-3.0-only`.

## Alternativas consideradas

- **Apache-2.0**: permite forks cerrados del núcleo y facilita la parte comercial, pero no protege el núcleo abierto. Descartada por decisión de Liga.
- **MPL-2.0**: copyleft por archivo; intermedio, pero menos conocido en el ecosistema Linux de escritorio y con protección más débil del conjunto.
- **GPL-3.0-or-later**: permitiría pasar a versiones futuras de la GPL sin consultar; se prefiere `-only` para no aceptar por adelantado una licencia que aún no existe.
