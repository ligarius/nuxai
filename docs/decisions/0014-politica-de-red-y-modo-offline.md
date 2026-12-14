# ADR 0014: Política de red, modo offline estricto y prueba de egreso

- Estado: aceptado (2026-12-12, Liga)
- Fecha: 2026-12-10

## Contexto

Local-first y "nunca enviar información local a servicios externos en silencio" son principios de Nuxai. Hoy son promesas: nada comprueba que un servicio no salga a la red. El roadmap revisado pide que sea verificable desde el Sprint 4.

## Decisión

1. **Denegar por defecto:** cada servicio de Nuxai arranca con `IPAddressDeny=any` de systemd y solo los que lo necesitan tienen `IPAddressAllow=` (por ejemplo `localhost`). El acceso a Internet pasa por un único componente autorizado (el router hacia el proveedor cloud y el Model Manager para descargas), con la política del usuario.
2. **Modo offline estricto:** un interruptor visible en Settings (Sprint 11) que corta todo egreso de los servicios de IA, incluidos proveedor cloud y descargas de modelos. El sistema operativo (por ejemplo actualizaciones de Ubuntu) se rige por su propia configuración y se muestra aparte.
3. **Aviso de uso de la nube:** cada petición que sale a un proveedor cloud se indica en la interfaz.
4. **Prueba de egreso en el CI desde el Sprint 4 (#56):** arranca los servicios, registra el tráfico saliente y falla ante cualquier conexión no autorizada; en modo offline exige cero conexiones.

### Egresos permitidos por servicio (#55)

| Servicio | Sprint | Egreso permitido | Cómo se aplica |
| --- | --- | --- | --- |
| `nuxai-ai-core` (gateway) | 4 | Ninguno | `IPAddressDeny=any` y `RestrictAddressFamilies=AF_UNIX`: ni siquiera puede crear sockets de red |
| Motor `llama-server` | 5 | Ninguno | Igual que el gateway; escucha en un socket Unix ([ADR 0019](0019-ciclo-de-vida-del-motor.md)) |
| `nuxai-modelo` (instalar el modelo inicial) | 5 | HTTPS a `huggingface.co` y sus CDN, solo durante una descarga que la persona pidió; ninguno con `--desde` | [ADR 0022](0022-instalar-el-modelo-inicial.md) (propuesto): usuario propio, lista de hosts en el programa y suma fija |
| Router hacia el proveedor cloud | 6 | Solo el proveedor autorizado, solo con permiso de la persona | Se decide en el ADR del Sprint 6 (cómo filtrar por destino, que no es una IP fija) |
| Model Manager | 7 | HTTPS a las fuentes de modelos permitidas ([ADR 0013](0013-cache-unica-de-modelos.md)), solo mientras descarga lo que la persona pidió | Se decide en el Sprint 7 |
| `ai-agentd`, `ai-indexer`, `ai-memory` | 12–16 | Ninguno en la beta | Igual que el gateway |

Todos los servicios de IA corren en el slice `nuxai.slice` ([ADR 0018](0018-presupuestos-de-recursos-y-oom.md)). La prueba de egreso mide todo lo que sale de ese slice, así que un servicio nuevo queda cubierto sin tocar la prueba. El tráfico del sistema (APT, NetworkManager, DHCP, hora) no está en ese slice: se rige por Ubuntu y se muestra aparte.

### Modo offline y cómo se ve

- En modo offline estricto ningún servicio del slice tiene egreso: el router y el Model Manager reciben `IPAddressDeny=any` sin excepciones.
- El estado se muestra en el panel y en Settings (Sprint 11), y el gateway lo expone a las aplicaciones. Mientras solo existan servicios sin egreso (Sprints 4 y 5), el sistema está de hecho siempre offline para la IA.

### Cómo mide la prueba (#56)

Una regla de `nftables` en la cadena de salida cuenta los paquetes que no van por `lo` y cuyo socket pertenece al cgroup `nuxai.slice` (expresión `socket cgroupv2`). La prueba arranca los servicios, los usa y falla si el contador no es cero. Además comprueba que cada unidad del slice declara `IPAddressDeny=any`. Un servicio de prueba que intenta salir a Internet tiene que hacerla fallar.

## Consecuencias

- Un servicio nuevo que intente salir a la red rompe el CI hasta que se justifique.
- Algo más de configuración por servicio (unidades de systemd).
- El modo offline estricto da una garantía que se puede comprobar, útil para usuarios y para Enterprise.

## Alternativas consideradas

- **Solo cortafuegos global (nftables) del sistema:** no distingue servicios y lo puede cambiar el usuario o otra app.
- **Confiar en la revisión de código:** no detecta dependencias que llaman a Internet por su cuenta.

## Referencias

- Directivas `IPAddressAllow=`/`IPAddressDeny=` de `systemd.resource-control(5)` (presentes en systemd 259 de Ubuntu 26.04).
- ADR 0005.
