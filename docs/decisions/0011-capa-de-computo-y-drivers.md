# ADR 0011: Capa de cómputo y drivers

- Estado: propuesto (borrador; se completa y se decide en el Sprint 2, #48)
- Fecha: 2026-12-10
- Acotado por: [ADR 0016](0016-ia-implicita-antes-que-agentes.md) (aceptado): la beta acelera solo con CPU y Vulkan; HIP/ROCm y el driver NVIDIA propietario pasan al Sprint 21. Este ADR decide los detalles dentro de ese límite.

## Contexto

Nuxai debe funcionar sin GPU y acelerar cuando el equipo tiene una (perfiles AI Pro y AI Workstation). El motor de la beta es llama.cpp ([ADR 0012](0012-alcance-de-la-beta.md)), que usa la biblioteca ggml con un backend por tipo de hardware.

Comprobado en la imagen `ubuntu:26.04` (resolute) con `apt-cache` el 2026-12-10:

| Paquete | Versión | Sección | Nota |
|---|---|---|---|
| `llama.cpp` | 8681+dfsg-1 | universe | Metapaquete; depende de `llama.cpp-tools` |
| `libggml0` | 0.9.11-1 | universe | Incluye el backend CPU; es lo único que instala `llama.cpp` |
| `libggml0-backend-vulkan` | — | universe | Sugerido, no instalado por defecto; usa `libvulkan1` y un ICD (Mesa o NVIDIA) |
| `libggml0-backend-hip` | — | universe | Sugerido; depende de `libamdhip64-7`, `libhipblas3` y `librocblas5` (ROCm) |
| `libggml0-backend-blas` | — | universe | Sugerido; acelera CPU con BLAS |
| `libggml0-backend-cuda` | — | — | Aparece como sugerencia pero no hay paquete en el archivo |
| `nvidia-cuda-toolkit` | 12.4.131 | multiverse | Toolkit de desarrollo, no un backend listo |
| `rocm` | 7.1.0-0ubuntu6 | universe | Pila ROCm de AMD |

Conclusión: sin elegir backends, el `llama.cpp` de Ubuntu solo usa CPU y los perfiles con GPU no aceleran.

## Preguntas que este ADR debe cerrar

1. **Kernel:** kernel GA de 26.04 o HWE cuando exista; qué hacer con GPUs nuevas que necesitan un kernel más reciente.
2. **Firmware:** `linux-firmware` completo o reducido; actualización por APT.
3. **Backend por perfil:** CPU (y BLAS) en AI Basic; Vulkan como backend común para GPU de cualquier marca; HIP/ROCm para AMD; CUDA para NVIDIA (no está en el archivo: reconstruir en el APT de Nuxai o no ofrecerlo en la beta).
4. **Drivers de NVIDIA:** driver propietario por `ubuntu-drivers` o solo Mesa/nouveau con Vulkan en la beta.
5. **NPU:** dentro o fuera de la beta (el roadmap la pone en el Sprint 21).
6. **Secure Boot y módulos fuera del árbol:** las dos opciones de abajo.
7. **Quién elige el backend:** `ai-hardware` detecta y recomienda; el gateway carga el backend; el usuario puede cambiarlo.

## Opciones de Secure Boot

| Opción | Cómo funciona | A favor | En contra |
|---|---|---|---|
| A. Solo módulos firmados por Canonical | Usar únicamente drivers que Ubuntu distribuye ya firmados para su kernel | Sin llaves propias; la cadena shim → kernel → módulo queda intacta | Depende de lo que Ubuntu firme para 26.04 (por verificar); menos drivers disponibles |
| B. DKMS con llave MOK | Los módulos se compilan en el equipo y se firman con una llave MOK que el usuario inscribe con `mokutil` en el arranque | Cualquier driver DKMS | Paso manual en el arranque; una llave MOK robada permite cargar módulos de un atacante; más difícil de explicar |

## Decisión

Pendiente. Se decide en el Sprint 2 con la matriz de hardware real (#52) y el modelo de amenazas v0.3 (#53). Propuesta inicial para discutir: Vulkan como backend de GPU por defecto (un solo paquete del archivo, sin drivers fuera del árbol en AMD e Intel), HIP/ROCm opcional para AMD, CUDA fuera de la beta, NPU fuera de la beta y Secure Boot con la opción A.

## Consecuencias

Se completan al decidir. Ya se sabe que cada backend de GPU añade bibliotecas grandes (ROCm, CUDA) que no deben ir en la ISO base, y que los drivers fuera del árbol entran en el modelo de amenazas.

## Alternativas consideradas

Se completan al decidir. Como mínimo: solo CPU en la beta (descartada por el roadmap: AI Pro y Workstation no tendrían sentido) y construir llama.cpp propio con todos los backends (más mantenimiento).

## Referencias

- Roadmap revisado: [docs/roadmap/README.md](../roadmap/README.md)
- ADR 0006 (Ubuntu 26.04), ADR 0009 y ADR 0012.
