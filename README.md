# Nuxai (nombre provisional)

**Sistema operativo Linux AI-Native**: la inteligencia artificial es una capacidad del sistema operativo, no una aplicación aislada.

Basado en **Ubuntu LTS** con un escritorio ligero **LXQt sobre labwc y Wayland**, una interfaz propia (AI Desktop Shell) y un ecosistema de IA **híbrido**: modelos locales, proveedores cloud (BYOK) y agentes que ejecutan tareas bajo permisos controlados.

> Estado: **Sprint 0 — definición y preparación.** Todavía no hay ISO descargable. ¡Las contribuciones son bienvenidas!

## Principios

AI-Native · Local-first · Cloud-ready · Privacidad · Seguridad · Modularidad · Universalidad · Eficiencia

## Arquitectura en 6 capas

| Capa | Contenido |
| --- | --- |
| 1. Sistema operativo | Ubuntu LTS, systemd, drivers, APT, Wayland, LXQt, labwc |
| 2. AI Desktop Shell | Assistant, Launcher, Search, Agent Center, System Monitor |
| 3. AI Core | AI Gateway (API tipo OpenAI), AI Router, sesiones y contexto |
| 4. AI Runtime | llama.cpp (por defecto), Ollama, vLLM, LocalAI y proveedores cloud, a elección (ADR 0009) |
| 5. Agent Runtime | Agentes, Tool Registry, MCP, permisos, sandbox, auditoría |
| 6. Datos y memoria | AI Memory, AI Indexer (RAG), SQLite + FTS5 + vectores |

## Estructura del repositorio

| Carpeta | Contenido |
| --- | --- |
| `distro/` | Base Ubuntu, paquetes, branding, instalador, construcción de ISO, repositorio APT, rollback, LXQt, labwc, Wayland |
| `applications/ai-desktop/` | AI Desktop Shell (React + TypeScript + Tauri) |
| `services/` | ai-core, ai-router, ai-agentd, ai-memory, ai-indexer, ai-hardware, ai-policy |
| `runtimes/` | Adaptadores de llama.cpp, Ollama, vLLM, LocalAI y proveedores cloud |
| `security/` | Permisos, sandbox, políticas, secretos, auditoría |
| `integrations/` | MCP, D-Bus, systemd, portales, escritorio |
| `tests/` | Unitarias, integración, seguridad, hardware, instalación |
| `docs/` | Arquitectura, desarrollo, producto, seguridad, decisiones (ADR), roadmap |
| `scripts/` | Build, setup, release |

## Roadmap

20 sprints de dos semanas hasta una beta pública (~10 meses). Detalle en [`docs/roadmap/`](docs/roadmap/README.md) y en los [hitos](https://github.com/ligarius/nuxai/milestones).

- [ ] **Fase 0 (S0–S3):** plataforma Linux y primera ISO instalable
- [ ] **Fase 1 (S4–S7):** AI Core — Gateway, motores locales, cloud y router, detección de hardware
- [ ] **Fase 2 (S8–S11):** AI Desktop Shell — Assistant, Launcher, Search
- [ ] **Fase 3 (S12–S15):** Agentes — Agent Runtime, MCP, permisos y sandbox, System Agent
- [ ] **Fase 4 (S16–S17):** Memoria y documentos — AI Memory, RAG
- [ ] **Fase 5 (S18–S19):** Integración y beta pública

## Ediciones

**Community** (gratis, open source) · **Pro** (suscripción) · **Enterprise** (licencia empresarial). BYOK funciona en todos los planes.

## Licencia

GPL-3.0 ([LICENSE](LICENSE), [ADR 0008](docs/decisions/0008-licencia.md)).

## Contribuir

Lee [CONTRIBUTING.md](CONTRIBUTING.md) y [CLAUDE.md](CLAUDE.md). Las decisiones técnicas están en [`docs/decisions/`](docs/decisions/).

---

*English:* Nuxai is an AI-native Linux operating system based on Ubuntu LTS with LXQt on labwc/Wayland, hybrid local/cloud AI and permission-controlled agents. Contributions in English or Spanish are welcome.
