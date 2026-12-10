# Modelo de amenazas de Nuxai (v0.1)

Se revisa al cierre de cada fase del roadmap.

## Activos

- Archivos y datos personales del usuario
- Claves de API y credenciales
- Integridad del sistema y del arranque
- Conversaciones, memoria e índice documental
- Infraestructura del proyecto: repositorio, claves de firma, CI, servidor APT
- Modelos de IA descargados

## Adversarios

- Malware y apps o herramientas maliciosas
- Contenido malicioso que intenta manipular a la IA (prompt injection)
- Atacante en la red
- Atacante con acceso físico (equipo robado)
- Atacante en la cadena de suministro (dependencias, CI, cuentas de mantenedores)
- Modelos o pesos manipulados

## Superficies de ataque

- AI Gateway y API local
- Agent Runtime y sus herramientas (comandos, archivos, red)
- Parsers de documentos (PDF, DOCX, Markdown)
- AI Desktop Shell (Tauri/webview)
- Instalación de apps, herramientas del Hub y modelos
- Repositorio APT y proceso de actualización
- Arranque y disco

## Controles principales

Ver la sección 11 de la especificación maestra: Secure Boot, LUKS2, AppArmor por servicio, sandbox de systemd, permisos por capacidades para agentes, sandbox por agente, separación instrucciones/datos, gateway sin puertos de red, modelos solo en formatos seguros y verificados, cortafuegos, claves en llavero cifrado, APT firmado con llave en hardware, builds reproducibles, SBOM, firmas Sigstore, análisis estático, fuzzing y auditorías externas.

## Riesgos aceptados en el MVP

- El sistema no es inmutable: se compensa con AppArmor estricto, snapshots antes de cada actualización y verificación de integridad de paquetes propios.
