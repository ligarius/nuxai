# Nuxai (nombre provisional)

**Sistema operativo Linux AI-Native**: la inteligencia artificial es una capacidad del sistema operativo, no una aplicación aislada.

Basado en **Ubuntu LTS** con un escritorio ligero **LXQt sobre labwc y Wayland**, una interfaz propia (AI Desktop Shell) y un ecosistema de IA **híbrido**: modelos locales, proveedores cloud (BYOK) y agentes que ejecutan tareas bajo permisos controlados.

> Estado: **Sprint 0 — validación de plataforma.** Todavía no hay ISO descargable. ¡Las contribuciones son bienvenidas!

## Principios

AI-Native · Local-first · Cloud-ready · Privacidad · Seguridad · Modularidad · Universalidad · Eficiencia

## Arquitectura en 6 capas

| Capa | Contenido |
| --- | --- |
| 1. Sistema operativo | Ubuntu LTS, systemd, drivers, APT, Wayland, LXQt, labwc |
| 2. AI Desktop Shell | Assistant, Launcher, Search, Agent Center, System Monitor |
| 3. AI Core | AI Gateway (API tipo OpenAI), AI Router, sesiones y contexto |
| 4. AI Runtime | Ollama, llama.cpp, proveedores cloud |
| 5. Agent Runtime | Agentes, Tool Registry, MCP, permisos, sandbox, auditoría |
| 6. Datos y memoria | AI Memory, AI Indexer (RAG), SQLite + FTS5 + vectores |

## Estructura del repositorio

| Carpeta | Contenido |
| --- | --- |
| `distro/` | Base Ubuntu, paquetes, branding, instalador, construcción de ISO, repositorio APT, rollback, LXQt, labwc, Wayland |
| `applications/ai-desktop/` | AI Desktop Shell (React + TypeScript + Tauri) |
| `services/` | ai-core, ai-router, ai-agentd, ai-memory, ai-indexer, ai-hardware, ai-policy |
| `runtimes/` | Ollama, llama.cpp, proveedores cloud |
| `security/` | Permisos, sandbox, políticas, secretos, auditoría |
| `integrations/` | MCP, D-Bus, systemd, portales, escritorio |
| `tests/` | Unitarias, integración, seguridad, hardware, instalación |
| `docs/` | Arquitectura, desarrollo, producto, seguridad, decisiones (ADR), roadmap |
| `scripts/` | Build, setup, release |

## Roadmap (beta en ~16 semanas)

- [ ] **Fase 0 (sem. 1–2):** Sprint 0 — Ubuntu + LXQt + labwc + Wayland, ISO experimental, CI
- [ ] **Fase 1 (sem. 3–5):** AI Runtime — Gateway, Ollama, un proveedor cloud, streaming
- [ ] **Fase 2 (sem. 6–8):** AI Desktop — Assistant con React + Tauri, atajo global
- [ ] **Fase 3 (sem. 9–11):** Agentes — Agent Runtime, MCP, permisos, sandbox, System Agent
- [ ] **Fase 4 (sem. 12–13):** Memoria y documentos — indexador, RAG con referencias
- [ ] **Fase 5 (sem. 14–16):** Integración y beta privada

## Ediciones

**Community** (gratis, open source) · **Pro** (suscripción) · **Enterprise** (licencia empresarial). BYOK funciona en todos los planes.

## Contribuir

Lee [CONTRIBUTING.md](CONTRIBUTING.md) y [AGENTS.md](AGENTS.md). Las decisiones técnicas están en [`docs/decisions/`](docs/decisions/).

---

*English:* Nuxai is an AI-native Linux operating system based on Ubuntu LTS with LXQt on labwc/Wayland, hybrid local/cloud AI and permission-controlled agents. Contributions in English or Spanish are welcome.
