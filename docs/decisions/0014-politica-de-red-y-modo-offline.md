# ADR 0014: Política de red, modo offline estricto y prueba de egreso

- Estado: propuesto
- Fecha: 2026-12-10

## Contexto

Local-first y "nunca enviar información local a servicios externos en silencio" son principios de Nuxai. Hoy son promesas: nada comprueba que un servicio no salga a la red. El roadmap revisado pide que sea verificable desde el Sprint 4.

## Decisión

1. **Denegar por defecto:** cada servicio de Nuxai arranca con `IPAddressDeny=any` de systemd y solo los que lo necesitan tienen `IPAddressAllow=` (por ejemplo `localhost`). El acceso a Internet pasa por un único componente autorizado (el router hacia el proveedor cloud y el Model Manager para descargas), con la política del usuario.
2. **Modo offline estricto:** un interruptor visible en Settings (Sprint 11) que corta todo egreso de los servicios de IA, incluidos proveedor cloud y descargas de modelos. El sistema operativo (por ejemplo actualizaciones de Ubuntu) se rige por su propia configuración y se muestra aparte.
3. **Aviso de uso de la nube:** cada petición que sale a un proveedor cloud se indica en la interfaz.
4. **Prueba de egreso en el CI desde el Sprint 4 (#56):** arranca los servicios, registra el tráfico saliente y falla ante cualquier conexión no autorizada; en modo offline exige cero conexiones.

Quedan por cerrar en #55: lista de egresos permitidos por servicio y cómo se muestra el estado offline.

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
