# Arquitectura de Nuxai

Resumen técnico de la [especificación maestra](../product/especificacion-maestra.md) y de los ADR en [`docs/decisions/`](../decisions/). Si este documento y un ADR no coinciden, manda el ADR; cualquier cambio de arquitectura se propone como ADR nuevo.

Principio rector: la inteligencia artificial es una capacidad del sistema operativo, no una aplicación aislada.

## Diagrama

```mermaid
flowchart TB
  subgraph C2["2. AI Desktop Shell (Tauri + React, Qt 6/QML)"]
    asistente["AI Assistant"]
    launcher["AI Launcher / AI Search"]
    agentcenter["AI Agent Center"]
    monitor["AI System Monitor / Settings"]
  end

  subgraph C3["3. AI Core: proceso ai-core (Rust)"]
    gateway["AI Gateway<br/>API compatible con OpenAI"]
    router["AI Router"]
    policy["ai-policy"]
    hw["ai-hardware"]
  end

  subgraph C4["4. AI Runtime"]
    llama["llama.cpp (único en la beta)"]
    ollama["Ollama (fase 6)"]
    vllm["vLLM (fase 6)"]
    localai["LocalAI (fase 6)"]
    cloud["Proveedores cloud (BYOK)"]
    models["AI Model Manager"]
  end

  subgraph C5["5. Agent Runtime: proceso ai-agentd"]
    agentmgr["Agent Manager"]
    tools["Tool Registry + MCP Connector"]
    perms["Permission Manager"]
    sandbox["Execution Engine en sandbox"]
    audit["Audit Log"]
  end

  subgraph C6["6. Datos y memoria"]
    memory["ai-memory<br/>historial y memoria"]
    indexer["ai-indexer<br/>SQLite + FTS5 + embeddings locales"]
  end

  subgraph C1["1. Sistema operativo (Ubuntu 26.04 LTS)"]
    os["kernel, systemd, APT firmado, AppArmor"]
    desk["Wayland + labwc + LXQt, portales, D-Bus"]
  end

  C2 -- "HTTP + SSE sobre socket Unix<br/>(token local)" --> gateway
  C2 -- "D-Bus" --> desk
  gateway --> router
  router --> policy
  router --> hw
  router --> llama
  router --> ollama
  router --> vllm
  router --> localai
  router -- "solo con autorización" --> cloud
  models --> llama
  models --> ollama
  agentmgr --> gateway
  agentmgr --> perms --> sandbox
  sandbox --> tools
  sandbox --> audit
  gateway --> memory
  gateway --> indexer
  gateway -. "servicio systemd sin root" .-> os
  agentmgr -. "servicio systemd sin root" .-> os
  indexer -. "servicio systemd sin root" .-> os
```

## Las seis capas

| Capa | Responsabilidad | Origen |
|---|---|---|
| 1. Sistema operativo | Ubuntu 26.04 LTS ([ADR 0006](../decisions/0006-version-ubuntu.md)), kernel, systemd, drivers, APT, Wayland, LXQt y labwc ([ADR 0002](../decisions/0002-escritorio-lxqt-labwc.md)) | Se integra desde Ubuntu, no se desarrolla |
| 2. AI Desktop Shell | Asistente, búsqueda, launcher, centro de agentes, monitor, notificaciones y configuración de IA | Propio |
| 3. AI Core | Gateway compatible con la API de OpenAI, router, sesiones, streaming, contexto y herramientas | Propio |
| 4. AI Runtime | llama.cpp, único motor local de la beta ([ADR 0012](../decisions/0012-alcance-de-la-beta.md)); Ollama, vLLM y LocalAI opcionales desde la fase 6 ([ADR 0009](../decisions/0009-motores-locales-y-actualizaciones.md)); proveedores cloud con BYOK, detección de hardware, Model Manager | Integración |
| 5. Agent Runtime | Agentes, herramientas, MCP, sandbox, permisos y auditoría | Propio |
| 6. Datos y memoria | Historial, memoria del usuario, índice documental, embeddings, configuración y registro de actividad | Propio |

## Servicios

El MVP arranca con **tres procesos** y solo separa otros cuando haya una necesidad técnica demostrable (especificación, sección 10).

| Servicio | Responsabilidad | Proceso en el MVP | Lenguaje | Sprint |
|---|---|---|---|---|
| `ai-core` | Gateway y administración de solicitudes | propio | Rust | 4 |
| `ai-router` | Selección de modelo y proveedor | dentro de `ai-core` | Rust | 6 |
| `ai-hardware` | Detección de CPU, RAM, GPU, VRAM y NPU | dentro de `ai-core` | Rust | 7 |
| `ai-policy` | Políticas y permisos | dentro de `ai-core` | Rust | 4 (base) y 16 (permisos de agentes) |
| `ai-agentd` | Ejecución de agentes y herramientas | propio | Rust | 14 |
| `ai-memory` | Historial y memoria | por decidir (ADR en el Sprint 13) | por decidir | 13 |
| `ai-indexer` | Indexación y recuperación documental | propio | por decidir (ADR en el Sprint 12) | 12 |

Las carpetas de cada servicio existen en [`services/`](../../services/). La especificación fija Rust para servicios de sistema y Python para la integración con el ecosistema de IA; el lenguaje de `ai-memory` y `ai-indexer` y la partición exacta se confirman con un ADR cuando empiece su sprint. Los sprints salen del [roadmap](../roadmap/README.md).

## Contratos de comunicación

| De → A | Transporte | Formato | Autenticación |
|---|---|---|---|
| Apps y shell → AI Gateway | HTTP sobre socket Unix; streaming con SSE como la API de OpenAI ([ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md)) | API compatible con OpenAI (chat, modelos, herramientas) | Token local con los permisos del usuario |
| Entre servicios propios | Socket Unix | HTTP/JSON interno, versionado | Credenciales del socket (usuario del proceso) y permisos del archivo |
| Servicios ↔ escritorio | D-Bus de sesión | Interfaces propias, se definen en el Sprint 11 | Política de D-Bus |
| Gateway → llama.cpp (Ollama, vLLM y LocalAI en la fase 6) | HTTP sobre socket Unix, sin TCP ([ADR 0014](../decisions/0014-politica-de-red-y-modo-offline.md), [ADR 0019](../decisions/0019-ciclo-de-vida-del-motor.md)) | API propia de cada runtime, detrás de un adaptador | Permisos del socket; nunca expuesto a la red |
| Router → nube | HTTPS con TLS verificado | API de cada proveedor, detrás de un adaptador | Clave BYOK leída del llavero del sistema |
| Agentes → herramientas | Execution Engine en sandbox; MCP para herramientas externas | JSON-RPC (MCP) o llamada interna | Permiso concedido en el Permission Manager |
| systemd → servicios | Unidades systemd | — | Usuario propio, `NoNewPrivileges`, `ProtectSystem=strict` |

Reglas que todos los contratos cumplen ([ADR 0005](../decisions/0005-seguridad-primero.md)):

- Ningún servicio escucha en `0.0.0.0`; nada se expone a la red.
- Ningún componente de IA corre como root.
- Ninguna solicitud con datos locales o privados va a la nube sin autorización expresa del usuario.
- Documentos, páginas web, correos y salidas de herramientas son datos, nunca instrucciones.
- Los cambios incompatibles en un contrato suben la versión de la API y se documentan en un ADR.

## Flujo de una solicitud

1. El usuario escribe en el AI Assistant.
2. El shell envía la solicitud al AI Gateway por el socket Unix, con su token local.
3. El router decide dónde procesarla según privacidad, hardware (`ai-hardware`), preferencias y disponibilidad. Si iría a la nube con datos locales, pide autorización primero.
4. El adaptador del runtime elegido (llama.cpp en la beta, o un proveedor cloud) genera la respuesta, que vuelve en streaming con Server-Sent Events ([ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md)), como la API de OpenAI.
5. Si hacen falta herramientas, el gateway delega en `ai-agentd`, que pide permiso, ejecuta en sandbox y registra todo en el Audit Log.
6. Si la consulta usa documentos, `ai-indexer` devuelve fragmentos con su fuente para que la respuesta los cite.

## Decisiones abiertas que afectan a la arquitectura

| Tema | Dónde se decide |
|---|---|
| Método de construcción de la ISO, sistema de archivos y snapshots | [ADR 0007](../decisions/0007-construccion-iso.md), aceptado |
| Sandbox de agentes (bubblewrap + seccomp o contenedores) | Sprint 14 (ADR 0016) |
| Proveedor cloud inicial | Sprint 6 |
| Arquitectura definitiva del AI Gateway | [ADR 0021](../decisions/0021-arquitectura-del-ai-gateway.md), aceptado |
| Presupuesto de RAM de Tauri | Sprint 8; piso medido de WebKitGTK en #138 |
| Identidad del cliente por `SO_PEERCRED` y datos por cuenta | [ADR 0023](../decisions/0023-multiusuario-local.md), aceptado; antes del Sprint 12 |
| Voz y OCR por el gateway | [ADR 0024](../decisions/0024-pipeline-de-voz.md), aceptado; Sprint 10 |
| Cola de admisión y prioridades en el gateway | [ADR 0025](../decisions/0025-control-de-admision-y-qos.md), aceptado; Sprint 6 |
| Cifrado en reposo de los datos de IA | [ADR 0026](../decisions/0026-cifrado-en-reposo.md), aceptado; Sprints 12–13 |
| Egreso por un solo proxy supervisado | [ADR 0027](../decisions/0027-egreso-supervisado.md), aceptado; Sprint 6 |
| Arranque medido y TPM + PIN | [ADR 0028](../decisions/0028-arranque-medido-y-sellado-tpm.md), aceptado; Sprint 18 |

Plan de pruebas: [tests/README.md](../../tests/README.md). Roadmap: [docs/roadmap/README.md](../roadmap/README.md). Modelo de amenazas: [docs/security/threat-model.md](../security/threat-model.md).
