# ADR 0023: Varias personas en el mismo equipo

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #148
- Ajustado por: [ADR 0029](0029-ruta-demo-y-alcance.md) (aceptado): se implementa después de la beta; la beta es monousuario

## Contexto

Revisión externa, hallazgo 2.1. Hoy Nuxai supone, sin decirlo, una sola persona por equipo:

- El [modelo de amenazas](../security/threat-model.md) no tiene al **otro usuario local** como adversario.
- El gateway ([ADR 0021](0021-arquitectura-del-ai-gateway.md)) acepta a cualquiera que lea `/run/nuxai/ai-core/token` (0640, grupo `nuxai`): el token es una identidad compartida del grupo. El gateway no sabe qué cuenta le habla (`services/ai-core/src/auth.rs` no usa `SO_PEERCRED`).
- No hay ningún requisito de aislamiento por persona para el historial (S9), el índice de documentos (S12) ni la memoria (S13). Si se construyen como servicios de sistema con una base compartida, una cuenta podría leer los documentos indexados de otra a través del gateway.
- Hay un solo motor cargado ([ADR 0019](0019-ciclo-de-vida-del-motor.md)): con cambio rápido de usuario, dos sesiones lo comparten.

Tiene que decidirse antes del Sprint 12, el primero que guarda datos de la persona.

## Decisión

Nuxai admite varias cuentas locales en el mismo equipo y las trata como adversarias entre sí: ninguna puede leer, a través de los servicios de IA, nada de otra.

1. **Adversario nuevo en el modelo de amenazas:** "otra cuenta local sin privilegios del mismo equipo", con acceso al grupo `nuxai`.
2. **Identidad por credenciales del socket.** El gateway lee el UID del cliente con `SO_PEERCRED` en cada conexión (`tokio::net::UnixStream::peer_cred`, existe en tokio 1.54) y ese UID es la identidad. El token compartido deja de ser la autenticación: queda, como mucho, como segunda barrera. Cómo obtener el UID por conexión con `axum::serve` (información de conexión del listener Unix) se comprueba en la documentación de axum 0.8 antes de implementarlo.
3. **Datos por persona, fuera de los servicios compartidos.** Historial, índice y memoria viven en el `$HOME` de cada cuenta (por ejemplo `~/.local/share/nuxai/`), los escribe un proceso que corre como esa cuenta (servicio de usuario de systemd), y el gateway nunca los abre con su propio usuario. El gateway solo enruta peticiones de inferencia; lo que lleve datos de la persona lo hace un servicio de la propia persona.
4. **Un motor, sin mezcla de contexto.** El motor sigue siendo uno ([ADR 0019](0019-ciclo-de-vida-del-motor.md)) y no guarda estado entre peticiones de cuentas distintas: la caché de prompts de `llama-server` (`cache_prompt`, slots) se desactiva o se vacía cuando cambia el UID. Si dos sesiones piden a la vez, decide la cola de admisión ([ADR 0025](0025-control-de-admision-y-qos.md)).
5. **Cambio rápido de usuario:** al bloquearse o cambiar de sesión, las peticiones en curso de la sesión que deja de estar activa se cancelan (la cancelación al desconectar ya existe en `llamacpp.rs`).

## Consecuencias

- Buenas: el gateway ya no confía en un archivo legible por todo un grupo; los datos de cada persona quedan bajo sus permisos de Unix y su cifrado ([ADR 0026](0026-cifrado-en-reposo.md)); una cuenta comprometida no ve lo de otra.
- Malas: índice y memoria por cuenta duplican trabajo si dos personas indexan la misma carpeta; desactivar la caché de prompts entre cuentas cuesta latencia (a medir); el gateway necesita su propio bucle de aceptación o la API de información de conexión de axum.
- RAM: sin cambio en 4 GB con una sola sesión; con dos sesiones abiertas el escritorio se duplica y el motor no. Cifra a medir en la VM de 4 GB con dos sesiones antes de aceptar que se ofrece en 4 GB.
- Seguridad: cierra el robo entre cuentas por la API local; no protege contra root.

## Alternativas consideradas

- **Una sola persona por equipo, por escrito:** más simple; deja fuera familias y equipos compartidos, que son el público de Nuxai, y obliga a documentar que cualquier cuenta del grupo `nuxai` ve todo.
- **Token por usuario emitido por un servicio:** resuelve la identidad, pero añade un servicio y un secreto que guardar; `SO_PEERCRED` da lo mismo sin secretos.
- **Datos por persona en una base compartida con columna de UID:** un fallo de una consulta expone a todos; los permisos de Unix por archivo son una barrera más fuerte.

## Verificaciones pendientes

- `peer_cred` por conexión con `axum::serve` y `UnixListener` en axum 0.8 (documentación de axum de la versión del `Cargo.lock`).
- Qué estado guarda `llama-server` 8681 entre peticiones (`--slots`, `cache_prompt`): `llama-server --help | grep -iE 'cache|slot'`.
