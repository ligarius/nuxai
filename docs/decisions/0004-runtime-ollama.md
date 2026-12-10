# ADR 0004: Ollama como runtime local inicial

- Estado: reemplazado por el ADR 0009
- Fecha: 2026-12-10

## Contexto

Se necesita instalar y administrar modelos locales con poco esfuerzo.

## Decisión

Ollama como runtime inicial; llama.cpp como alternativa para control fino y equipos sin GPU. vLLM fuera del MVP de escritorio.

## Consecuencias

El AI Gateway debe abstraer el runtime para poder cambiarlo.
