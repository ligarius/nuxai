# ADR 0003: APT y snapshots en el MVP

- Estado: aceptado
- Fecha: 2026-12-10

## Contexto

Un sistema inmutable por imágenes da más seguridad pero aumenta la complejidad inicial.

## Decisión

El MVP usa APT con repositorio propio firmado y un mecanismo de snapshots y recuperación. La actualización por imágenes se evalúa después.

## Consecuencias

El sistema no es inmutable en el MVP; la recuperación debe probarse con actualizaciones fallidas.
