# ADR 0031: Plataforma primero, con la distro como vehículo de referencia

- Estado: aceptado (2026-12-16, Liga)
- Fecha: 2026-12-16
- Issue: #190
- Relacionado: [ADR 0029](0029-ruta-demo-y-alcance.md) (ruta demo), [ADR 0021](0021-arquitectura-del-ai-gateway.md) (AI Gateway)

## Contexto

Tres revisiones externas (2026-12-16) preguntaron qué es Nuxai: una distribución de Linux, una plataforma de IA local que corre en cualquier Linux o un ecosistema de herramientas y agentes. El ADR 0029 fija el orden de trabajo (ruta demo M1–M4); faltaba fijar para quién es esa demo. Lo que existe en `main`: ISO instalable con LUKS2, btrfs y vuelta atrás; AI Gateway en Rust sobre socket Unix; llama.cpp bajo demanda; modelo instalable con SHA-256; conversación sin red medida en una VM de 4 GB.

Las opciones se compararon en el documento "Nuxai: plataforma, distro o ecosistema" (2026-12-16): A, plataforma primero; B, distro primero; C, ecosistema primero.

## Decisión

Liga eligió **A** el 2026-12-16:

1. El producto central es el **AI Core**: gateway con API compatible con OpenAI sobre socket Unix, motor bajo demanda, modelo verificado, admisión y modo sin red.
2. La **ISO de Nuxai sigue siendo el vehículo de referencia**: la primera release (M1.1) es la ISO firmada, y cada hito de la ruta demo se demuestra y se mide primero en ella.
3. Después de publicar M1, el AI Core se empaqueta para instalarse en Ubuntu 26.04 estándar (#190), con su prueba en un sistema limpio. Las cifras de RAM se miden en los dos (Ubuntu y Nuxai).
4. Hub, agentes y MCP siguen fuera de M1–M4 (ADR 0029).

## Consecuencias

- Más gente puede probar el AI Core sin reinstalar su sistema.
- Un paquete más que mantener sobre el mismo código, y mediciones duplicadas.
- Riesgo de que la distro quede como accesorio: se mitiga con el punto 2.
- Lo que solo importa a la distro (branding profundo, Calamares más allá del disco limpio, arranque dual) no entra en la ruta crítica antes de M4.

## Alternativas consideradas

- **B. Distro primero:** el instalador, el hardware real y los parches de universe (#155) pasarían a la ruta crítica de M1, y el AI Core solo existiría dentro de Nuxai.
- **C. Ecosistema primero:** contradice los ADR 0012, 0016 y 0029; agrega la superficie de seguridad más grande sin una base demostrada.
