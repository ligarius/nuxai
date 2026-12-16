# ADR 0029: Ruta demo (M1–M4) antes que más arquitectura, y beta monousuario

- Estado: aceptado (2026-12-16, Liga)
- Fecha: 2026-12-16
- Issue: #176
- Ajusta: [ADR 0012](0012-alcance-de-la-beta.md) (orden de trabajo), [ADR 0023](0023-multiusuario-local.md) (cuándo), [ADR 0027](0027-egreso-supervisado.md) (cuándo)

## Contexto

Tres revisiones externas coincidieron el 2026-12-16: el proyecto tiene 28 ADR y una ISO instalable, pero ninguna persona puede todavía descargar Nuxai, instalarlo y conversar con su modelo. El avance se ha medido por sprints cerrados y ADR aceptados, no por capacidades que una persona pueda ejercer. Entre el PR #129 y el #172 pasó un día.

Tres ADR aceptados el 2026-12-15 añaden trabajo antes de la primera demo:

- [ADR 0023](0023-multiusuario-local.md): aislamiento por cuenta en historial, índice y memoria, "antes del Sprint 12".
- [ADR 0027](0027-egreso-supervisado.md): proxy de egreso único "para el Sprint 6".
- [ADR 0026](0026-cifrado-en-reposo.md): ya decide que no hay una segunda capa de cifrado por archivo en la beta; no añade trabajo antes de la demo, pero el usuario no lo sabe.

## Decisión

1. **Dos carriles.** El roadmap ([`docs/roadmap/README.md`](../roadmap/README.md)) se organiza en:
   - **Ruta demo**, vertical y en orden estricto: M1 (instalar y conversar sin red) → M2 (dictado y lectura) → M3 (documentos con referencias) → M4 (actualización, recuperación y nube opcional). Un hito se declara cumplido solo con sus criterios medidos, los comandos y su salida publicados en `docs/`.
   - **Endurecimiento**, horizontal: cada tarea lleva una fecha (el hito antes del cual se cierra) o una declaración de alcance (después de la beta). Nunca bloquea la ruta demo salvo que esta lo diga.
2. **Regla de triage:** un trabajo entra en la ruta demo solo si bloquea la demo. Lo demás va al carril de endurecimiento.
3. **Beta monousuario.** La beta se instala y se usa con una sola cuenta de persona. El aislamiento entre cuentas del ADR 0023 pasa a después de la beta; hasta entonces el instalador crea una sola cuenta y la documentación lo dice. Los datos de IA de esa cuenta siguen viviendo en su `/home` y no en una base de sistema compartida, para no cerrar la puerta al ADR 0023.
4. **Egreso por nombre a nivel de aplicación en la beta.** El proxy único del ADR 0027 pasa a después de la beta. Hasta entonces cada servicio con red filtra sus destinos por nombre (como ya hace `nuxai-modelo`), el slice de IA sigue con `IPAddressDeny=` y la prueba de egreso del CI, y el límite queda escrito en el [modelo de amenazas](../security/threat-model.md): el filtrado por nombre lo hace el propio servicio y la resolución DNS no se supervisa.
5. **Cifrado en reposo:** en M1–M4 el índice y la memoria se protegen con LUKS2 y permisos de Unix, como ya decide el ADR 0026, y la interfaz lo dice con un aviso visible la primera vez que se indexa o se guarda algo.
6. **Fuera de M1–M4:** agentes, MCP, servicio de memoria (S13), Hub, motores distintos de llama.cpp, multiusuario, proxy de egreso único y cifrado propio por archivo. Siguen en el plan de la beta o de la fase 6 según el ADR 0012, pero no se empiezan hasta que M4 esté cumplido o Liga lo decida.

## Consecuencias

- Buenas: la primera release y la primera demo dejan de competir con arquitectura que todavía nadie usa; cada hito tiene un criterio que una persona puede comprobar.
- Malas: la beta no sirve para un equipo compartido entre personas que no confían entre sí; el egreso por nombre depende de que cada servicio aplique bien su lista (cubierto por la prueba de egreso del CI, no por el sistema).
- RAM: ninguna. Seguridad: el límite del punto 4 se acepta por escrito, con la prueba de egreso como control compensatorio.

## Alternativas consideradas

- **Seguir el roadmap de 20 sprints tal cual:** mantiene el orden por capas; la primera capacidad usable llega en el Sprint 9 y la release depende de cerrar el Sprint 3 entero.
- **Recortar ADR 0023 y 0027 sin ADR:** más rápido, pero deja dos ADR aceptados contradichos por el roadmap, que el chequeo de coherencia y las reglas del proyecto no permiten.
- **Implementar el proxy único antes de M4 (S6):** cierra el hueco del DNS antes, pero añade un servicio nuevo con red a la ruta de la nube opcional; se revisa con este ADR si M4 lo necesita.
