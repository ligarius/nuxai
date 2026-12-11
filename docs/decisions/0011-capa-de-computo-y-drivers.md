# ADR 0011: Capa de cómputo y drivers

- Estado: propuesto (decisión lista para aceptar; #48)
- Fecha: 2026-12-11
- Issue: #48
- Acotado por: [ADR 0016](0016-ia-implicita-antes-que-agentes.md) (aceptado): la beta acelera solo con CPU y Vulkan; HIP/ROCm y el driver NVIDIA propietario pasan al Sprint 21. Este ADR decide los detalles dentro de ese límite.

## Contexto

Nuxai debe funcionar sin GPU (caso base, [ADR 0015](0015-caso-base-4-gb-sin-gpu.md)) y acelerar cuando el equipo tiene una (perfiles AI Pro y AI Workstation). El motor de la beta es llama.cpp ([ADR 0012](0012-alcance-de-la-beta.md)), que usa la biblioteca ggml con un backend por tipo de hardware.

Comprobado en la imagen `ubuntu:26.04` (resolute) con `apt-cache` y `dpkg -c`, con main, restricted, universe y multiverse activados, el 2026-12-11:

| Pieza | Paquete | Versión | Origen | Nota |
|---|---|---|---|---|
| Kernel | `linux-generic` | 7.0.0-48.48 | main | Firmado por Canonical (`linux-image-*-generic`: "Signed kernel image") |
| Kernel HWE | `linux-generic-hwe-26.04` | 7.0.0-48.48 | main | Hoy apunta al mismo kernel que GA; cambiará a kernels más nuevos en las versiones puntuales |
| Firmware | `linux-firmware` | 20260319.git217ca6e4 | main | Metapaquete de 18 paquetes; suman 677 613 KiB instalados (≈ 662 MiB). Los más grandes: qualcomm-misc 160 MiB, nvidia-graphics 104 MiB, intel-wireless 97 MiB |
| Motor | `llama.cpp` | 8681+dfsg-1 | universe | Solo instala `libggml0` (backend CPU) |
| Backend CPU | `libggml0` | 0.9.11-1 | universe | Trae variantes por CPU (también sin AVX2) |
| Backend BLAS | `libggml0-backend-blas` | 0.9.11-1 | universe | Opcional, acelera la CPU |
| Backend Vulkan | `libggml0-backend-vulkan` | 0.9.11-1 | universe | 54 MiB instalados; depende solo de `libvulkan1` |
| Backend HIP | `libggml0-backend-hip` | 0.9.11-1 | universe | 1 047 MiB instalados más 31 dependencias de ROCm |
| Backend CUDA | `libggml0-backend-cuda` | — | — | No existe en el archivo |
| Drivers Vulkan | `mesa-vulkan-drivers` | 26.2.4 | main | ICD de AMD (`radeon`, RADV), Intel (`intel`, `intel_hasvk`), NVIDIA libre (`nouveau`, NVK), virtio y `lvp` (lavapipe, Vulkan por CPU) |
| NVIDIA propietario | `nvidia-driver-580`, `nvidia-driver-595`, `linux-modules-nvidia-580-open-generic` | 580.196.07 | restricted | Módulos ya compilados para el kernel del archivo; `modinfo nvidia.ko` (580-open) da `signer: Canonical Ltd. Kernel Module Signing` |
| NPU | módulos `intel_vpu`, `amdxdna` | kernel 7.0 | main | Están en `linux-modules`; no hay backend de NPU en `libggml0` ni pila de usuario (`intel-npu-driver`) en el archivo |
| Secure Boot | `shim-signed` 1.59, `mokutil` 0.7.2 | | main | |

## Decisión

1. **Kernel:** el metapaquete `linux-generic-hwe-26.04`. Hoy es el mismo kernel 7.0 que GA, y con él Nuxai recibe por APT los kernels nuevos de las versiones puntuales de 26.04, que traen soporte para GPU recientes. Sin kernels propios.
2. **Firmware:** `linux-firmware` completo, por APT y con las actualizaciones de Ubuntu. Recortar paquetes de servidor (Mellanox, Marvell Prestera, Netronome, QLogic: unos 103 MiB) se puede proponer después con medición, pero no afecta a la RAM, que es el límite del caso base.
3. **Backends por perfil en la beta:**

   | Perfil | Backend | Paquetes | Driver |
   |---|---|---|---|
   | AI Basic (sin GPU, 4–8 GB) | CPU | `llama.cpp`, `libggml0` | — |
   | AI Pro y Workstation con GPU AMD, Intel o NVIDIA | Vulkan | `libggml0-backend-vulkan`, `libvulkan1`, `mesa-vulkan-drivers` | Mesa: RADV, ANV/hasvk o NVK |
   | Cualquiera | CPU como respaldo si Vulkan falla o no hay GPU | — | — |

   La ISO base lleva CPU y Vulkan: 54 MiB más el driver Mesa, sin módulos fuera del árbol. BLAS queda fuera hasta medir si mejora frente a las variantes de CPU de `libggml0`.
4. **Fuera de la beta (S21):** HIP/ROCm (más de 1 GiB), el driver NVIDIA propietario y CUDA, que además no tiene paquete y habría que construirlo.
5. **NPU:** fuera de la beta. El kernel ya trae los drivers, pero ggml no tiene backend para ellas.
6. **Secure Boot:** opción A, solo módulos firmados por Canonical. La beta no necesita ningún módulo fuera del árbol. En S21 el driver NVIDIA también entra por esta vía (`linux-modules-nvidia-*-generic` de restricted), sin DKMS ni llave MOK.
7. **Quién elige el backend:** `ai-hardware` detecta la GPU y recomienda; el gateway carga el backend (S5); la persona puede cambiarlo. Si Vulkan no arranca o va más lento que la CPU en la medición, se usa CPU ([ADR 0020](0020-recomendacion-por-medicion.md)).

## Opciones de Secure Boot

| Opción | Cómo funciona | A favor | En contra |
|---|---|---|---|
| A. Solo módulos firmados por Canonical (elegida) | Usar únicamente drivers que Ubuntu distribuye ya firmados para su kernel | Sin llaves propias; la cadena shim → kernel → módulo queda intacta; comprobado que el driver NVIDIA 580 (open) tiene módulos firmados por Canonical en restricted | Solo los drivers que Canonical compila; una GPU que pida otro driver espera a Ubuntu |
| B. DKMS con llave MOK | Los módulos se compilan en el equipo y se firman con una llave MOK que el usuario inscribe con `mokutil` en el arranque | Cualquier driver DKMS | Paso manual en el arranque; una llave MOK robada permite cargar módulos de un atacante; necesita compilador en el sistema |

## Consecuencias

- Una ISO sin drivers fuera del árbol: Secure Boot funciona sin pasos extra y el modelo de amenazas (#53) no tiene que cubrir llaves MOK en la beta.
- Las GPU NVIDIA aceleran en la beta solo con NVK (Mesa). Qué generaciones soporta NVK en Mesa 26.2 y su rendimiento frente al driver propietario están por comprobar en la matriz (#52).
- `lvp` (lavapipe) permite probar el backend Vulkan en el CI sin GPU: comprueba que carga, no que acelera.
- La aceleración real se confirma en hardware (#52). Si Vulkan no mejora frente a CPU en un perfil, ese perfil recomienda CPU.

## Verificaciones pendientes

- Tokens/s con Vulkan frente a CPU, mismo modelo y equipo (#52): `llama-bench -m <modelo.gguf> -ngl 0` y `llama-bench -m <modelo.gguf> -ngl 99` en un equipo con GPU AMD, Intel y NVIDIA (NVK).
- Que el backend Vulkan carga con lavapipe en el contenedor: `VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json llama-cli --list-devices`.
- Secure Boot activo en la ISO instalada (S3): `mokutil --sb-state` y `lsmod` sin módulos sin firmar (`cat /proc/sys/kernel/tainted` igual a 0).
- Que `linux-generic-hwe-26.04` se separa de GA en 26.04.1: `apt-cache policy linux-generic-hwe-26.04 linux-generic` tras esa versión.

## Alternativas consideradas

- **Solo CPU en la beta:** descartada; AI Pro y Workstation no tendrían sentido.
- **Kernel GA (`linux-generic`):** se queda fijo en 7.0 durante todo el ciclo y deja sin soporte GPU nuevas.
- **Construir llama.cpp propio con todos los backends:** más mantenimiento y builds propios para una persona; se revisa en S21 si el archivo no alcanza.
- **HIP/ROCm en la beta:** más de 1 GiB y solo AMD; Vulkan ya cubre AMD con Mesa.
- **DKMS con MOK:** ver la tabla de Secure Boot.

## Referencias

- Roadmap revisado: [docs/roadmap/README.md](../roadmap/README.md)
- [ADR 0006](0006-version-ubuntu.md), [ADR 0009](0009-motores-locales-y-actualizaciones.md), [ADR 0012](0012-alcance-de-la-beta.md), [ADR 0016](0016-ia-implicita-antes-que-agentes.md) y [ADR 0020](0020-recomendacion-por-medicion.md).
