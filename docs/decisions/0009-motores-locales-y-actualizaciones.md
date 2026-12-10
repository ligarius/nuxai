# ADR 0009: Varios motores de modelos locales a elección y todo actualizable

- Estado: aceptado
- Fecha: 2026-12-10
- Reemplaza: ADR 0004 (Ollama como runtime local inicial)
- Ajustado por: [ADR 0012](0012-alcance-de-la-beta.md) (propuesto): la beta lleva solo llama.cpp; Ollama, vLLM, LocalAI, el Hub y los canales pasan a la fase 6. El plan de la sección "Plan en el roadmap" queda reemplazado por el del [roadmap revisado](../roadmap/README.md).

## Contexto

El ADR 0004 elegía Ollama como único runtime inicial. Desde entonces:

- El ADR 0006 comprobó que `ollama` no está en los repositorios de Ubuntu 26.04 y que `llama.cpp` sí (universe).
- Nuxai debe funcionar sin GPU y ser liviano.
- La persona responsable del proyecto decidió que se habiliten todos los motores conocidos y que cada usuario elija, y que todo se pueda actualizar: motores, modelos y CLIs.

Motores considerados: llama.cpp, Ollama, vLLM y LocalAI.

## Decisión

**1. Los cuatro motores se pueden usar; el usuario elige.**

| Motor | Papel | Perfil recomendado | Origen del paquete |
|---|---|---|---|
| llama.cpp (`llama-server`) | **Por defecto**, viene instalado | AI Basic (solo CPU) y superiores | Ubuntu universe; si va atrasado, reconstruido en el APT de Nuxai |
| Ollama | Opcional desde el Hub | AI Basic y AI Pro | Archivo oficial empaquetado en el APT de Nuxai con suma verificada (ADR 0006) |
| vLLM | Opcional desde el Hub | AI Workstation (GPU). Tiene backend CPU, pero está pensado para servidores | Imagen OCI oficial fijada por digest, ejecutada con podman |
| LocalAI | Opcional desde el Hub | AI Pro y AI Workstation | Imagen OCI oficial o binario oficial fijado por versión y suma |

- El AI Gateway habla con todos mediante un **adaptador por motor** con la misma interfaz interna. Ollama, vLLM, LocalAI y `llama-server` ofrecen API compatible con OpenAI; el adaptador traduce lo que falte. Cambiar de motor no cambia nada para las aplicaciones.
- `ai-hardware` detecta el equipo y **recomienda** un motor y modelos; el usuario puede cambiarlo en el Model Manager.
- Por defecto solo hay **un motor activo** a la vez, para no gastar RAM. Se pueden activar más a mano.
- Ningún motor viene con modelos grandes preinstalados. Cada motor opcional se instala solo cuando el usuario lo elige.

**2. Todo se puede actualizar, y todo se puede deshacer.**

| Qué | Cómo se actualiza | Cómo se verifica | Cómo se vuelve atrás |
|---|---|---|---|
| Sistema y motores en APT (llama.cpp, Ollama) | Repositorio APT firmado de Nuxai | Firma del repositorio | Snapshot del sistema (ADR 0003) o versión anterior del paquete |
| Motores en contenedor (vLLM, LocalAI) | Nueva imagen publicada en el catálogo del Hub | Digest fijado en un manifiesto firmado por Nuxai | Volver al digest anterior, que se conserva |
| Modelos | Model Manager consulta la fuente (por ejemplo Hugging Face u Ollama) | Suma SHA-256 del archivo y fuente en lista permitida | Se conserva la versión anterior hasta confirmar la nueva |
| CLIs de IA y herramientas del Hub | Catálogo del Hub con versión fijada | Firma o suma publicada por el proyecto de origen, y manifiesto firmado por Nuxai | Versión anterior conservada |

- Un solo comando y una sola pantalla para todo: `nuxai update` y la sección Actualizaciones del AI Desktop, que muestran qué cambia y piden confirmación.
- Las actualizaciones de seguridad del sistema se aplican solas por defecto (`unattended-upgrades`). El resto se ofrece y el usuario decide.
- Canales `stable` y `testing`. El usuario normal está en `stable`.
- Nada se actualiza con `curl | sh` ni con descargas sin verificar.

**3. Seguridad igual para todos los motores (ADR 0005).**

- Cada motor corre con su propio usuario de sistema o en contenedor sin root, con sandbox de systemd o de podman.
- Escucha solo en socket Unix o `127.0.0.1`, nunca en la red, y solo el AI Gateway habla con él.
- Una actualización que falla la verificación se descarta y se avisa.

## Consecuencias

- Más trabajo de mantenimiento: cuatro adaptadores y cuatro fuentes de actualización. Se mitiga con una batería de pruebas común que todos los adaptadores deben pasar.
- llama.cpp por defecto mantiene la ISO liviana y funciona sin GPU desde el primer arranque.
- vLLM y LocalAI dependen de podman e imágenes grandes; por eso son opcionales y se recomiendan solo en perfiles con GPU.
- El MVP necesita el catálogo firmado del Hub y el comando `nuxai update` antes de la beta.
- El modelo de amenazas suma dos riesgos: imágenes o modelos manipulados (mitigado con digest, sumas y lista de fuentes) y motores desactualizados (mitigado con avisos en `nuxai update`).

## Plan en el roadmap

- **Sprint 4:** interfaz común de adaptadores en el AI Gateway.
- **Sprint 5 (H2):** llama.cpp como motor por defecto y adaptador de Ollama.
- **Sprint 7 (H4):** Model Manager con selección de motor, recomendación de `ai-hardware` y actualización de modelos.
- **Sprints 7 a 11:** adaptadores de vLLM y LocalAI, instalables desde el Hub.
- **Sprint 19 y Fase 6 (S25):** `nuxai update` completo con canales y vuelta atrás, probado en la beta.

## Alternativas consideradas

- **Solo Ollama (ADR 0004):** fácil de usar, pero no está en Ubuntu 26.04 y deja fuera a quien prefiera otro motor.
- **Solo llama.cpp:** lo más liviano, pero menos cómodo para gestionar modelos y no aprovecha GPUs potentes como vLLM.
- **Todos activos a la vez:** gasta RAM y amplía la superficie de ataque sin beneficio para la mayoría.

## Referencias

- ADR 0003, 0004, 0005 y 0006.
- Instalación de vLLM en CPU: <https://docs.vllm.ai/en/stable/getting_started/installation/cpu/>
- Instalación de LocalAI en Linux: <https://localai.io/docs/installation/linux/>
- Instalación manual de Ollama en Linux: <https://docs.ollama.com/linux>
