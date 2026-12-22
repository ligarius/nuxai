# ADR 0012: Alcance de la beta

- Estado: aceptado (2026-12-11, Liga)
- Fecha: 2026-12-10
- Ajusta: ADR 0009 (motores locales a elección y todo actualizable)
- Ajustado por: [ADR 0016](0016-ia-implicita-antes-que-agentes.md) (aceptado): OCR en la beta, índice y búsqueda antes que los agentes, agentes de solo lectura en la beta y aceleración con CPU + Vulkan
- Ajustado por: [ADR 0029](0029-ruta-demo-y-alcance.md) (aceptado): orden de trabajo por la ruta demo M1–M4

## Contexto

El ADR 0009 habilita cuatro motores locales (llama.cpp, Ollama, vLLM y LocalAI), un Hub de herramientas y CLIs con catálogo firmado, y `nuxai update` para todo, con canales. Con 20 sprints hasta la beta, eso son cuatro adaptadores, cuatro fuentes de actualización y un catálogo firmado que compiten con el gateway, los agentes y la memoria. El roadmap revisado (2026-12-10) reduce el alcance de la beta.

## Decisión

La beta pública (Sprint 19, H11) incluye:

| Dentro de la beta | Fuera de la beta (fase 6) |
|---|---|
| Un motor local: llama.cpp, con backend según hardware ([ADR 0011](0011-capa-de-computo-y-drivers.md)) | Adaptador de Ollama (S22) |
| Un proveedor cloud con BYOK | vLLM y LocalAI (S23) |
| IA implícita: dictado (STT), lectura en voz alta (TTS) y OCR locales (S10) | Voz avanzada (S22) |
| `nuxai update` para sistema, motor y modelos, con vuelta atrás | Canales `stable`/`testing` y rollback completo (S25) |
| Herramientas MCP autorizadas de solo lectura con manifiesto estático (S15) | Hub de herramientas y CLIs con catálogo firmado (S23) |
| Launcher de LXQt; AI Search sobre el índice (S12) | NPU, HIP/ROCm, driver NVIDIA propietario y más GPUs (S21) |
| Agentes de solo lectura con registro (S14–S16) | System Agent con acciones, escritura y ejecución (S24) |
| Aceleración con CPU y Vulkan | |

Lo que sigue vigente del ADR 0009:

- La interfaz común de adaptadores en el gateway (Sprint 4), para que sumar motores después no cambie las aplicaciones.
- La meta de que el usuario elija motor y de que todo sea actualizable y reversible: se cumple en la fase 6.
- Las reglas de seguridad por motor (sin root, solo socket local, verificación antes de instalar).

## Consecuencias

- Menos superficie de ataque y de mantenimiento en la beta: un adaptador, una fuente de actualización y sin imágenes de contenedor.
- Quien prefiera Ollama, vLLM o LocalAI espera a la fase 6. Se mitiga con la interfaz común de adaptadores desde el Sprint 4 y con la API compatible con OpenAI de `llama-server`.
- El dictado y la lectura llegan antes que los agentes: aportan valor con poco riesgo y prueban el gateway con otro tipo de carga.
- La batería de pruebas común de adaptadores (ADR 0009) se escribe igual en el Sprint 4, con un solo adaptador real y uno de prueba.

## Alternativas consideradas

- **Mantener el ADR 0009 tal cual:** no cabe en 20 sprints sin recortar seguridad o pruebas.
- **Ollama como motor único:** no está en el archivo de Ubuntu 26.04 (ADR 0006) y añade empaquetado propio desde el día uno.
- **Sin IA implícita en la beta:** se pierde el valor de menor riesgo y el gateway llega a los agentes sin haber servido a otra carga real.

## Referencias

- Roadmap revisado: [docs/roadmap/README.md](../roadmap/README.md)
- ADR 0006 y ADR 0009.
