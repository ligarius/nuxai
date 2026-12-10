#!/usr/bin/env bash
# Construye la ISO de Nuxai en out/.
# El método (mkosi o livecd-rootfs) se decide en el ADR 0007 (Sprint 3, issue #4).
# Hasta entonces este script falla a propósito para que nadie crea que hay una ISO.
set -euo pipefail

echo "build-iso.sh: el método de construcción aún no está decidido (ADR 0007, issue #4)." >&2
echo "Cuando exista, este script debe dejar la imagen en out/nuxai-<versión>-amd64.iso." >&2
exit 2
