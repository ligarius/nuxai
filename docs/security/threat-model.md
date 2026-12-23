# Modelo de amenazas de Nuxai (v0.2)

Se revisa al cierre de cada fase del roadmap. v0.2: revisión del Sprint 0 (2026-12-10), ajustada el mismo día con la revisión del roadmap (#47). La v0.3, con la capa de cómputo, se escribe en el Sprint 2 (#53).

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
- Firmware, drivers o bibliotecas de GPU vulnerables o manipulados
- Otra cuenta local del mismo equipo ([ADR 0023](../decisions/0023-multiusuario-local.md))

## Superficies de ataque

- AI Gateway y API local
- Agent Runtime y sus herramientas (comandos, archivos, red)
- Parsers de documentos (PDF, DOCX, Markdown)
- AI Desktop Shell (Tauri/webview)
- Instalación de apps, herramientas del Hub y modelos
- Repositorio APT y proceso de actualización
- Arranque y disco, incluidos los módulos del kernel fuera del árbol (drivers de GPU) y la llave MOK
- Caché de modelos compartida entre apps
- Micrófono y audio (dictado y lectura locales)
- CI de GitHub Actions: acciones de terceros, binarios descargados en los workflows y permisos del token
- Scripts de desarrollo que instalan paquetes con `sudo` en el equipo de quien contribuye

## Controles principales

Ver la [sección 11 de la especificación maestra](../product/especificacion-maestra.md#11-seguridad-y-privacidad): Secure Boot, LUKS2, AppArmor por servicio, sandbox de systemd, permisos por capacidades para agentes, sandbox por agente, separación instrucciones/datos, gateway sin puertos de red, modelos solo en formatos seguros y verificados, cortafuegos, claves en llavero cifrado, APT firmado con llave en hardware, builds reproducibles, SBOM, firmas Sigstore, análisis estático, fuzzing y auditorías externas.

Los cuatro servicios de IA (gateway, motor, puente del motor e instalador de modelos) corren con su perfil AppArmor de `distro/apparmor/` en modo enforce. Si un archivo de modelo malicioso toma el control del motor, el perfil le corta ejecutar programas, usar la red y leer archivos de la persona.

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

## Cambios por la revisión del roadmap

| Cambio | Efecto en el riesgo | Tratamiento |
|---|---|---|
| Un solo motor local en la beta (ADR 0012) | Menos superficie: un adaptador, una fuente de actualización y sin imágenes de contenedor hasta la fase 6 | Los riesgos de Ollama, vLLM y LocalAI de la tabla anterior pasan a la fase 6 |
| Capa de cómputo en la fase 0 (ADR 0011) | Drivers propietarios, módulos fuera del árbol y firmware amplían la base de confianza del arranque; una llave MOK mal guardada permite cargar módulos firmados por un atacante | Política de drivers y firma de módulos decidida en la puerta de la fase 0; análisis completo en la v0.3 (#53) |
| Caché única de modelos compartida (ADR 0013) | Un modelo manipulado afecta a todas las apps; una app podría escribir en la caché de otra | Solo el servicio dueño de la caché escribe; las apps leen; verificación de suma SHA-256 antes de usar y licencia registrada |
| Modo offline estricto y prueba de egreso (ADR 0014) | Local-first deja de depender de la buena conducta de cada servicio | Servicios con `IPAddressDeny=` de systemd por defecto y prueba de egreso en el CI desde el Sprint 4 (#56) |
| Firma de releases con llave en hardware desde el Sprint 3 | Antes, la primera ISO se habría publicado sin un proceso de firma definido | La ISO del Sprint 3 se firma con llave en hardware; queda en la puerta de la fase 0 |
| Rollback probado antes de la ISO | Una actualización rota sin vuelta atrás deja el equipo inservible (sistema no inmutable, ADR 0003) | Prueba de rollback en QEMU (#54) en la puerta de la fase 0 |
| Dictado y lectura locales en el Sprint 10 | El micrófono es un dato sensible | Permiso explícito de micrófono, sin red y desactivable |
| Agentes de solo lectura en la beta y CPU + Vulkan (ADR 0016) | Sin escritura ni ejecución de agentes en la beta; sin drivers NVIDIA propietarios ni ROCm en la base de confianza de la beta | La puerta de la fase 3 se aplica a herramientas de lectura; escritura, ejecución, NVIDIA y ROCm se analizan al entrar en la fase 6 |

## Decisiones de la revisión externa (2026-12-15)

Aceptadas; todavía no implementadas. Cada una baja un riesgo concreto:

| ADR | Riesgo | Control decidido | Sprint |
|---|---|---|---|
| [0023](../decisions/0023-multiusuario-local.md) | Hoy el token del gateway es una identidad compartida por el grupo `nuxai`; una cuenta podría leer lo que otra indexó | Identidad por `SO_PEERCRED`, datos de IA en el `$HOME` de cada cuenta, el motor no mezcla contexto entre cuentas | Antes del S12 |
| [0025](../decisions/0025-control-de-admision-y-qos.md) | Una app puede saturar el único motor y dejar sin dictado al resto | Cola acotada por prioridad y `429` | S6 |
| [0026](../decisions/0026-cifrado-en-reposo.md) | Índice, memoria e historial legibles con el equipo robado o desde la swap | Raíz y `/home` en LUKS2 (`/boot` sin cifrar), datos por cuenta y swap solo en zram | S12–S13 |
| [0027](../decisions/0027-egreso-supervisado.md) | Cada servicio con red propia multiplica los caminos de fuga | Un solo proxy de egreso con lista de destinos; los demás servicios sin red | S6 |
| [0028](../decisions/0028-arranque-medido-y-sellado-tpm.md) | Un initrd o cargador manipulado captura la frase de LUKS2 | Desbloqueo con TPM2 + PIN sellado a las mediciones del arranque (#154) | S18 |

## Ruta demo y egreso por nombre (ADR 0029, aceptado)

Con el [ADR 0029](../decisions/0029-ruta-demo-y-alcance.md) (aceptado), la beta llega sin el proxy de egreso único del [ADR 0027](../decisions/0027-egreso-supervisado.md) y sin aislamiento entre cuentas del [ADR 0023](../decisions/0023-multiusuario-local.md):

| Límite aceptado | Riesgo | Control compensatorio |
|---|---|---|
| El filtrado por nombre de destino lo hace cada servicio con red (hoy `nuxai-modelo`; en M4, el proveedor cloud) | Un fallo en la lista o en su aplicación deja salir a un destino no permitido; la resolución DNS no la supervisa el sistema | Slice de IA con `IPAddressDeny=` por defecto; excepciones por servicio en `tests/security/egreso-por-nombre.list`; prueba de egreso en el CI; nube solo con permiso por envío y aviso |
| Beta monousuario | Una segunda cuenta en el mismo equipo podría leer los datos de IA de la primera a través del gateway | El instalador crea una sola cuenta; los datos de IA viven en el `/home` de la persona; la documentación lo declara |
| Sin cifrado propio de índice y memoria | Con la sesión abierta, un proceso de la misma cuenta lee el índice en claro | LUKS2 con el equipo apagado ([ADR 0026](../decisions/0026-cifrado-en-reposo.md)); aviso visible la primera vez que se indexa |

## Llave de firma en software (ADR 0030, propuesto)

| Riesgo aceptado | Efecto | Control compensatorio |
|---|---|---|
| La llave que firma las releases vive en el computador de la mantenedora, no en un token | Un malware que capture la frase de paso puede firmar como Nuxai | Frase de paso larga; llave nunca en el CI; las notas de la release lo declaran; revocación publicada si el equipo se compromete; fin de la excepción al tener token |

## Salida del modelo hacia la interfaz (revisión externa 1.3)

| Hallazgo | Riesgo | Tratamiento |
|---|---|---|
| Una inyección hace que el modelo escriba una imagen, una etiqueta o un CSS que el cliente carga solo | Exfiltración sin clic de lo que haya en el contexto | El gateway reemplaza imágenes y etiquetas con URL remota (`guard.rs`, con pruebas adversariales en el CI); lo que un filtro de texto no ve (imágenes por referencia, CSS, SVG) lo cubre el [contrato de renderizado seguro](renderizado-seguro.md), requisito del Sprint 8 |

## ISO e instalación (Sprint 3, ADR 0007)

| Hallazgo | Riesgo | Tratamiento |
|---|---|---|
| `/boot` va sin cifrar, porque el GRUB firmado no abre LUKS2 con Argon2id | Con acceso físico se puede cambiar el initrd; Secure Boot verifica shim, GRUB y el núcleo, pero no el initrd | Raíz y `/home` en LUKS2; medir el arranque con el TPM y evaluar un initrd firmado (UKI) en una tarea aparte |
| La ISO lleva un instalador desatendido (`nuxai-autoinstalar`) que borra un disco sin preguntar | Un arranque de la ISO podría borrar un disco sin que nadie lo pida | Solo corre en máquinas virtuales (`ConditionVirtualization=vm`), solo si la VM recibe la configuración por fw_cfg de QEMU, y exige `CONFIRMAR=BORRAR-TODO`; se borra del sistema instalado |
| El instalador gráfico (Calamares) corre como root en la sesión live | Un módulo con red podría filtrar datos (geolocalización por IP, envío del registro de instalación) | Configuración propia sin `geoip`, sin la comprobación `internet` y sin `uploadServer`, verificado por `tests/unit/calamares-config.sh`; Calamares y su configuración se borran del sistema instalado (`nuxai-post-instalar`) |
| El marcador de pruebas (`nuxai-marcador-arranque`) escribe en `ttyS0` | En hardware real podría escribir en un dispositivo serie | Solo corre en máquinas virtuales, sin red (`PrivateNetwork=yes`) y sin acceso a `/home` |
| Contraseñas del instalador en un archivo de configuración | Una contraseña en un archivo puede quedar en un registro | Se leen como `CLAVE=valor` sin ejecutar el archivo, se pasan por stdin a `cryptsetup` y `chpasswd` (nunca como argumento) y la copia en `/run` se borra al terminar; en el CI son aleatorias por ejecución |
| Paquetes de la ISO desde una instantánea de `snapshot.ubuntu.com` | Un espejo manipulado podría colar paquetes | APT verifica la firma del archivo de Ubuntu (`ubuntu-keyring`) también en la instantánea; la lista de paquetes de cada ISO se publica (`.manifest`) |

## IA en la imagen e instalación del modelo (Sprint 5, ADR 0022)

| Hallazgo | Riesgo | Tratamiento |
|---|---|---|
| La ISO trae el AI Gateway y el motor (#123) | Más servicios en la imagen | Sin root, solo sockets Unix, en `nuxai.slice`; el motor solo corre con peticiones; el usuario de la sesión necesita el grupo `nuxai` |
| `nuxai-modelo` es el primer componente de IA con red (ADR 0022) | Un servicio con egreso podría usarse para sacar datos o bajar algo malicioso | Solo descarga el modelo fijado (revisión y SHA-256), por HTTPS a `huggingface.co` y sus CDN, también en las redirecciones; usuario propio `nuxai-modelos` sin root y sin acceso a `/home`; no queda residente; con `--desde` no usa la red; la prueba de egreso exige cero paquetes sin una descarga pedida |
| Cualquier cuenta del grupo `nuxai` puede lanzar una descarga de 1,2 GB | Uso de disco y red sin que lo pida un administrador | Una instalación a la vez, tope de tamaño, comprobación de espacio libre; un archivo que no coincide se borra antes de llegar a la carpeta del motor |

## Asistente de escritorio (ADR 0033, #182)

| Hallazgo | Riesgo | Tratamiento |
|---|---|---|
| La ISO trae `nuxai-asistente` (QML con anfitrión C++), que se abre con Súper+Espacio y muestra texto del modelo | Una respuesta manipulada por inyección podría cargar recursos remotos (imagen, CSS, SVG) al mostrarse, o ejecutar algo | Corre como la persona, sin root ni servicio propio; habla solo con el socket Unix del gateway con el token del grupo `nuxai`; el motor QML no tiene red (fábrica que rechaza todo) y los mensajes van en `Text.PlainText`; el QML se carga solo desde recursos compilados. Pruebas: `tests/unit/asistente-nucleo.sh` (respuesta hostil sin ninguna conexión al servidor espía; con `RichText` la prueba falla) |
| Se compila al construir la ISO, fuera de dpkg | Un binario sin paquete escapa a la lista de paquetes de la imagen | Entra en el SBOM con su SHA-256, versión y licencia (`scripts/build/sbom-spdx.py --asistente`) y usa solo Qt 6 de Ubuntu |
| La prueba de la VM deja `python3-pyatspi`, `at-spi2-core` y `wtype` en el sistema instalado | Un teclado virtual de Wayland permite a un proceso de la sesión teclear en otras ventanas | Ya venían en la imagen live para la prueba de Calamares; el bus de accesibilidad es el mismo que usan los lectores de pantalla (#159); queda pendiente decidir si `wtype` sale del sistema instalado |
