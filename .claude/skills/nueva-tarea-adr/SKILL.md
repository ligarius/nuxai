---
name: nueva-tarea-adr
description: Crear una tarea de desarrollo o un ADR de Nuxai con la plantilla del proyecto. Úsala cuando pidan registrar trabajo nuevo, partir una épica en tareas o documentar una decisión de arquitectura.
---

# Crear una tarea o un ADR

## ¿Tarea o ADR?

- **ADR** si la decisión cambia la arquitectura, una tecnología, la seguridad, la licencia o algo difícil de revertir, o si contradice un ADR existente.
- **Tarea** para todo lo demás: trabajo concreto dentro de la fase actual del roadmap.

Antes de crear nada, revisa `docs/roadmap/README.md` para confirmar a qué sprint pertenece. Si es de una fase futura, dilo y no la conviertas en tarea del sprint actual.

## Crear una tarea

1. Usa la plantilla `.github/ISSUE_TEMPLATE/tarea.md` y completa todas las secciones: objetivo, alcance (qué entra y qué no), archivos afectados, requisitos técnicos con enlaces a documentación oficial, criterios de aceptación verificables, pruebas esperadas y resultado esperado.
2. Título: `S<sprint>-<nn> <verbo> <qué>`, por ejemplo `S1-02 Configurar AppArmor para el AI Gateway`. Mira los issues del sprint para elegir el siguiente número.
3. Etiquetas: `sprint-<n>` si existe, `fase-<n>`, y `seguridad`, `decision`, `distro` o `ci` según corresponda.
4. Hito (milestone): el número del hito es el sprint más uno (Sprint 0 es el hito 1).
5. Si la tarea es grande (más de unos días), pártela en varias.
6. Créala con `gh issue create` o la API de GitHub solo si la persona lo pidió; si no, entrega el texto listo para pegar.

## Crear un ADR

1. Busca el número siguiente: `ls docs/decisions/`.
2. Copia la plantilla: `cp docs/decisions/0000-plantilla.md docs/decisions/NNNN-titulo-corto.md`.
3. Completa:
   - **Estado:** `propuesto`.
   - **Fecha:** hoy (AAAA-MM-DD).
   - **Contexto:** el problema y las restricciones (ligero, sin GPU, seguridad primero, Ubuntu LTS).
   - **Decisión:** una frase clara y luego el detalle.
   - **Consecuencias:** buenas y malas, incluido el impacto en seguridad y en RAM.
   - **Alternativas consideradas:** al menos dos, con por qué se descartaron.
4. Si reemplaza a otro ADR, cambia el estado del anterior a `reemplazado por NNNN`.
5. Cita fuentes verificables. No afirmes datos de versiones o rendimiento sin un enlace.
6. Abre un PR solo con el ADR; se implementa cuando se acepta.
