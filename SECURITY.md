# Política de seguridad

La seguridad es la prioridad número uno de Nuxai.

## Reportar una vulnerabilidad

- Repórtala **de forma privada** en **Security → Report a vulnerability** de este repositorio. No abras un issue público.
- Respuesta inicial: dentro de 72 horas.
- Objetivo para vulnerabilidades críticas: parche en 7 días.
- Publicamos un aviso (y CVE cuando corresponda) cuando el parche está disponible, dando crédito a quien lo reportó si lo desea.

## Alcance

Todo el código de este repositorio, las imágenes ISO, el repositorio APT de Nuxai y la infraestructura de actualizaciones.

## Principios

- Ningún componente de IA corre como root.
- Los agentes operan con permisos por capacidades, en sandbox, con confirmación humana para acciones sensibles y registro de todo.
- Documentos, páginas web y salidas de herramientas son datos no confiables, nunca instrucciones.
- Sin telemetría por defecto. Nada sale a la nube sin autorización del usuario.

Ver `docs/security/threat-model.md`.
