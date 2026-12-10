# ADR 0005: Seguridad como prioridad número uno

- Estado: aceptado
- Fecha: 2026-12-10

## Contexto

Nuxai permite que agentes de IA actúen sobre el equipo. Una vulnerabilidad grave dañaría a los usuarios y la confianza en el proyecto.

## Decisión

- Ningún componente de IA corre como root; servicios con usuario propio, AppArmor y sandbox de systemd.
- Agentes con permisos por capacidades, sandbox por agente y confirmación humana de acciones sensibles.
- Contenido externo tratado siempre como dato no confiable.
- Cada fase del roadmap tiene una puerta de seguridad; la beta requiere auditoría externa.
- Cadena de suministro protegida: builds reproducibles en CI, SBOM, firmas, dependencias fijadas y escaneadas, 2FA y revisión obligatoria.

## Consecuencias

Más trabajo por fase y algunas funciones llegan más tarde, a cambio de un producto confiable.
