# ADR 0022: Instalar el modelo inicial antes del Model Manager

- Estado: aceptado (2026-12-14, Liga)
- Fecha: 2026-12-14

## Contexto

Desde #123 la ISO trae el AI Gateway y el motor llama.cpp, pero no el modelo: ninguna ISO lleva modelos grandes (#70) y Qwen3.5 2B Q4_K_M pesa 1,2 GB. El criterio del Sprint 5 es conversar sin Internet y sin GPU, así que la persona necesita una forma de poner el modelo inicial ahora.

Lo que hay decidido no alcanza:

- [ADR 0014](0014-politica-de-red-y-modo-offline.md) prohíbe todo egreso a los servicios de IA de los Sprints 4 y 5 y deja las descargas al Model Manager del Sprint 7, "con su ADR".
- [ADR 0013](0013-cache-unica-de-modelos.md) (propuesto) describe la caché única del Model Manager, que se implementa en el Sprint 7 (H4).
- [ADR 0009](0009-motores-locales-y-actualizaciones.md) exige suma SHA-256 y fuente en lista permitida para los modelos.
- `CLAUDE.md`: ningún componente de IA corre como root y no se desarrollan módulos fuera de la fase actual.

El modelo inicial ya está elegido por medición (#115): `unsloth/Qwen3.5-2B-GGUF` en la revisión `f6d5376be1edb4d416d56da11e5397a961aca8ae`, archivo `Qwen3.5-2B-Q4_K_M.gguf`, SHA-256 `aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223`, licencia Apache 2.0.

## Decisión

Un servicio mínimo, `nuxai-modelo`, instala **solo el modelo inicial fijado**, verificado por SHA-256, cuando la persona lo pide. Es un puente: el Model Manager del Sprint 7 lo reemplaza y hereda su carpeta y su usuario.

1. **Quién lo pide.** El comando `nuxai-modelo` lo puede usar cualquier cuenta del grupo `nuxai` (las mismas que pueden usar el gateway, [ADR 0021](0021-arquitectura-del-ai-gateway.md)), sin `sudo`. Habla con el servicio por un socket Unix `/run/nuxai/modelo.sock` (0660, grupo `nuxai`) activado por systemd: no hay proceso residente.
2. **Quién escribe.** El trabajo lo hace `nuxai-modelo@.service`, una instancia por conexión, con usuario propio `nuxai-modelos` (sysusers), en `nuxai.slice`, sin root, `ProtectSystem=strict` y solo `/var/lib/nuxai/modelos` escribible. El motor y el gateway solo leen esa carpeta.
3. **Qué instala.** Un único modelo fijado en `/usr/lib/nuxai/modelo-inicial.conf` (repositorio, revisión, archivo, SHA-256, tope de tamaño y licencia). No acepta otro modelo ni otra revisión: el catálogo es del Sprint 7.
4. **Dos formas de traerlo:**
   - `nuxai-modelo instalar`: descarga por HTTPS de `https://huggingface.co/<repo>/resolve/<revisión>/<archivo>`.
   - `nuxai-modelo instalar --desde ARCHIVO`: sin red. El comando lee el archivo con los permisos de la persona y lo envía por el socket; el servicio no lee carpetas personales.
5. **Verificación antes de usar.** Se comprueba el espacio libre antes de empezar; el archivo se escribe en `/var/lib/nuxai/modelos/.parcial/`, se calcula su SHA-256 mientras llega, se comprueba la cabecera GGUF sin cargarlo y solo si todo coincide se renombra a su sitio (`rename` atómico). Si no coincide, se borra. La licencia se muestra antes de descargar.
6. **Egreso.** Es el único componente de IA con egreso antes del Sprint 6, y solo durante una descarga pedida:
   - La instancia tiene `RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6` y no lleva `IPAddressDeny=any`, porque los servidores de Hugging Face no tienen IP fija.
   - El programa solo conecta por HTTPS a `huggingface.co` y sigue redirecciones únicamente a `cdn-lfs.huggingface.co` y a subdominios de `hf.co`, el dominio de sus CDN (por ejemplo `cdn-lfs.hf.co`, `cas-bridge.xethub.hf.co` o `us.aws.cdn.hf.co`, que cambia según la región del cliente); cualquier otro destino corta la descarga. La integridad no depende de los hosts: la da la suma.
   - Con `--desde` no hay conexiones de red.
   - `tests/security/egreso-por-nombre.list` registra la excepción para la unidad `nuxai-modelo@.service` con sus hosts (`egreso-permitido.list` va por IP y no sirve aquí). La prueba de egreso sigue exigiendo cero paquetes de todo lo demás del slice, y cero de `nuxai-modelo` cuando no se pidió una descarga.
   - Cómo lo tratan las pruebas: `tests/unit/unidades-systemd.sh` acepta sin `IPAddressDeny=any` solo las unidades de esa lista, y a ellas les exige `User=` y `RestrictAddressFamilies=`. `tests/security/egreso-test.sh` revisa los servicios que están corriendo en el slice; una instancia de `nuxai-modelo` solo existe durante una descarga pedida, así que esa prueba sigue exigiendo `IPAddressDeny=any` a todo lo que corre.
   - Cuando exista el modo offline estricto (Sprint 11), también corta esta descarga.
7. **Herramientas.** Python 3 de la imagen con la biblioteca estándar (`urllib`, `hashlib`, `ssl` con las CA del sistema). Ninguna dependencia nueva.

ADR 0014 se actualiza: en la tabla de egresos se añade `nuxai-modelo` (Sprint 5, solo descarga pedida del modelo inicial).

## Consecuencias

- Se cumple el criterio del Sprint 5 sin meter 1,2 GB en la ISO y sin root.
- La persona puede instalar sin Internet desde un pendrive (`--desde`), útil en equipos sin red.
- Se adelanta una parte pequeña del Sprint 7. Para no duplicar trabajo, la carpeta, el usuario y la verificación se diseñan para que el Model Manager los reutilice; el formato de caché direccionada por contenido de ADR 0013 queda para entonces.
- Seguridad: aparece el primer componente de IA con red. Se acota con usuario propio, sin root, egreso solo durante una descarga pedida, lista de hosts y suma fija; un archivo manipulado nunca llega a la carpeta del motor. Cualquier cuenta del grupo `nuxai` puede lanzar una descarga de 1,2 GB, igual que ya puede usar el motor.
- RAM: nada en reposo (sin proceso residente). Durante la descarga, un proceso de Python con lecturas por bloques; se fija `MemoryMax=` al medirlo.
- Disco: 1,2 GB en `/var/lib/nuxai/modelos`, en el subvolumen `@` (entra en los snapshots de snapper: se revisa en el Sprint 7 si conviene un subvolumen aparte).

## Alternativas consideradas

- **Meter el modelo en la ISO:** la ISO pasaría de 1,4 a 2,6 GB y contradice #70.
- **Descargar al construir la imagen o en el primer arranque sin preguntar:** egreso silencioso, contra ADR 0014.
- **`sudo nuxai-modelo` que descarga como root:** más simple, pero un componente de IA correría como root y leería datos de la red.
- **Esperar al Model Manager (Sprint 7):** el Sprint 5 no podría cumplir su criterio en el sistema real.
- **Filtrar el egreso por IP con `IPAddressAllow=`:** los CDN de Hugging Face cambian de IP; la lista quedaría vieja y rompería la descarga.

## Referencias

- `systemd.socket(5)` (`Accept=yes`, `SocketGroup=`, `SocketMode=`) y `systemd.exec(5)` (`RestrictAddressFamilies=`, `StateDirectory=`) de systemd 259 en Ubuntu 26.04.
- URL `resolve/<revisión>` de Hugging Face, ya usada en `scripts/bench/` (#116) y en `prompt-injection-modelo.yml` (#122).
- ADR 0009, 0013, 0014, 0018, 0019, 0021; #70, #115, #123, #124.
