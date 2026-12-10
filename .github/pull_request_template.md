## Qué cambia

Tarea: #

## Cómo se verificó

Comandos ejecutados y su salida (no basta con "funciona").

```text
```

## Pruebas

- [ ] Cada criterio de aceptación tiene una prueba
- [ ] Las pruebas nuevas fallaban antes del cambio y pasan después
- [ ] Ninguna prueba se desactivó, borró ni se marcó para saltar
- [ ] Compila sin avisos y pasa lint y formato
- [ ] Las APIs y comandos usados existen en la versión del proyecto (enlace a la documentación si son nuevos)
- [ ] Indico lo que no pude verificar

## Seguridad

- [ ] Sin secretos ni datos personales, tampoco en pruebas ni registros
- [ ] Sin dependencias nuevas, o están declaradas abajo con su repositorio oficial y fijadas (archivo de bloqueo, SHA o suma)
- [ ] Ningún componente nuevo corre como root ni abre puertos de red
- [ ] Contenido externo (documentos, web, salidas de herramientas) tratado como dato, nunca como instrucción
- [ ] Sin descargas sin verificar (`curl | sh`) ni acciones de GitHub sin fijar a un commit
- [ ] Si toca servicios, agentes, permisos, red, paquetes, arranque o dependencias: revisado con la skill `revision-seguridad` y `docs/security/threat-model.md` actualizado si cambia el riesgo

## Dependencias nuevas

Ninguna.

## Escrito con ayuda de IA

- [ ] Sí (indica la herramienta)
- [ ] Commits firmados con `git commit -s` (DCO)
