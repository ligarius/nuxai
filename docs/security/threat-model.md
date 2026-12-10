# Modelo de amenazas de Nuxai (v0.2)

Se revisa al cierre de cada fase del roadmap. v0.2: revisión del Sprint 0 (2026-12-10).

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
- CI de GitHub Actions: acciones de terceros, binarios descargados en los workflows y permisos del token
- Scripts de desarrollo que instalan paquetes con `sudo` en el equipo de quien contribuye

## Controles principales

Ver la sección 11 de la especificación maestra: Secure Boot, LUKS2, AppArmor por servicio, sandbox de systemd, permisos por capacidades para agentes, sandbox por agente, separación instrucciones/datos, gateway sin puertos de red, modelos solo en formatos seguros y verificados, cortafuegos, claves en llavero cifrado, APT firmado con llave en hardware, builds reproducibles, SBOM, firmas Sigstore, análisis estático, fuzzing y auditorías externas.

## Riesgos aceptados en el MVP

- El sistema no es inmutable: se compensa con AppArmor estricto, snapshots antes de cada actualización y verificación de integridad de paquetes propios.

## Lecciones del Sprint 0

| Hallazgo | Riesgo | Tratamiento |
|---|---|---|
| Casi todo el escritorio (LXQt, labwc, portales, Calamares, SDDM, podman) está en **universe**, sin parches de seguridad de Canonical fuera de Ubuntu Pro (ADR 0006) | Vulnerabilidades sin parche en paquetes del sistema base | Seguir los avisos de esos paquetes y reconstruirlos en el APT propio cuando haga falta; revisarlo en cada puerta de fase |
| `ollama` no está en los repositorios de Ubuntu 26.04 | Instalarlo con `curl \| sh` rompería la verificación de la cadena de suministro | Empaquetar el archivo oficial en el APT propio con su suma verificada, servicio con usuario `ollama` (ADR 0006) |
| `gitleaks-action` tiene una licencia de uso propietaria | Dependencia del CI con condiciones que pueden cambiar | Se usa el binario oficial de gitleaks (MIT) con SHA-256 fijado en el workflow |
| Los tags de acciones pueden moverse | Una acción comprometida entra en el CI | Todas las acciones fijadas por SHA del commit; Dependabot propone las actualizaciones |
| Un PR de prueba dejó una clave RSA falsa en una rama del repositorio | Con `--all`, gitleaks bloqueaba todos los PR por una rama ajena | gitleaks analiza solo el historial de `HEAD`; la rama de prueba se borra |
| `scripts/setup/dev-env.sh` usa `sudo apt-get` | Un cambio malicioso en el script se ejecutaría con privilegios en el equipo del desarrollador | Solo instala paquetes de Ubuntu con nombre fijo; cambios en `scripts/` requieren revisión; no modifica grupos ni configuración del sistema |
| Liga es la única mantenedora | Una sola cuenta comprometida controla el repositorio | 2FA obligatorio, protección de `main` y reporte privado de vulnerabilidades (puerta de la fase 0) |
| Varios motores locales a elección (ADR 0009) | Imágenes de contenedor o modelos manipulados; más superficie de ataque | Imágenes fijadas por digest en un manifiesto firmado, sumas SHA-256 de modelos, lista de fuentes permitidas, un solo motor activo por defecto, cada motor sin root y solo en socket local |
| Todo actualizable (ADR 0009) | Motores o CLIs desactualizados con fallas conocidas; una actualización rota deja el sistema sin IA | `nuxai update` avisa de versiones con fallas, verifica firma y suma antes de instalar y conserva la versión anterior para volver atrás |
