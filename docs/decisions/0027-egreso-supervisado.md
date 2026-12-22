# ADR 0027: Egreso supervisado por un solo proxy

- Estado: aceptado (2026-12-15, Liga)
- Fecha: 2026-12-15
- Issue: #152
- Ajustado por: [ADR 0029](0029-ruta-demo-y-alcance.md) (aceptado): el proxy único llega después de la beta

## Contexto

Revisión externa, hallazgo 2.5. El [ADR 0014](0014-politica-de-red-y-modo-offline.md) deja los servicios de IA sin red (`IPAddressDeny=any`) y la prueba de egreso cuenta paquetes del slice `nuxai.slice`. El primer servicio con red, `nuxai-modelo` ([ADR 0022](0022-instalar-el-modelo-inicial.md)), rompe ese modelo en tres puntos:

- **Filtra en su propio código.** `nuxai-modelo@.service` no lleva `IPAddressDeny=any` porque la IP de Hugging Face no se conoce de antemano; quien limita los destinos es el script (`distro/ia/nuxai-modelo`). Un fallo del script es un servicio con red abierta.
- **Acepta cualquier subdominio de `hf.co`**, porque el CDN cambia de nombre según la región.
- **El DNS sale por `systemd-resolved`**, fuera del slice: la prueba de egreso no ve esas consultas, y una consulta DNS ya es una fuga (el nombre pedido sale).

El Sprint 6 trae el router cloud, que también necesita salir a destinos por nombre (el proveedor que elija la persona) y que dejó abierto cómo filtrar por destino.

## Decisión

Todo egreso de los servicios de IA pasa por **un único proxy de egreso**, `nuxai-egreso`, y ningún otro servicio de IA tiene red.

1. `nuxai-egreso` es un proxy HTTP `CONNECT` que escucha **solo en un socket Unix** (sin TCP), corre con su usuario, en `nuxai.slice`, y es el único servicio del slice con `IPAddressAllow` a Internet.
2. **Lista permitida por nombre**, por servicio cliente (identificado por `SO_PEERCRED`): `nuxai-modelo` → `huggingface.co` y los nombres exactos de su CDN que se midan; el router → el proveedor elegido por la persona. Nombres exactos o sufijos acotados y escritos en `/etc/nuxai/egreso.d/`, nunca "cualquier subdominio" sin justificar en el ADR que lo añada.
3. **DNS dentro del proxy:** el proxy resuelve él mismo, por el resolver del sistema, solo nombres de la lista; el resto de servicios no puede resolver nada. Así la consulta DNS también queda dentro de la política y del registro.
4. **TLS de extremo a extremo:** el proxy no termina TLS (no ve contenido); el cliente verifica el certificado contra el nombre pedido. El proxy comprueba que el SNI del `ClientHello` coincide con el nombre del `CONNECT`.
5. **Auditoría:** cada conexión deja un registro local con servicio, nombre, bytes y hora (nunca contenido). El indicador de "uso de la nube" del [ADR 0014](0014-politica-de-red-y-modo-offline.md) lee de aquí.
6. **Modo offline estricto:** el proxy rechaza todo; es un solo interruptor.
7. **Router cloud (S6):** envía al proveedor solo a través del proxy; el filtrado por destino es la lista del punto 2, y la decisión de *si* se puede enviar (privacidad) sigue en el router.

## Consecuencias

- Buenas: un solo punto de política, registro y modo offline; la prueba de egreso puede exigir "cero paquetes fuera del proxy"; el DNS deja de escaparse; `nuxai-modelo` vuelve a `IPAddressDeny=any`.
- Malas: un servicio más, siempre en el camino de la red de IA; hay que mantener los nombres del CDN de Hugging Face (si cambian, la descarga falla cerrada, que es lo correcto).
- RAM: un proceso pequeño en Rust (a medir; el gateway, de tamaño parecido, ocupa unos 2 MB de PSS según el [ADR 0021](0021-arquitectura-del-ai-gateway.md)). Solo arranca cuando un cliente se conecta (activación por socket), así que en reposo no cuesta.
- Seguridad: mejora; el proxy es un componente crítico y necesita fuzzing de su parser de `CONNECT` y del `ClientHello`.

## Alternativas consideradas

- **Aceptar el límite aplicativo y escribirlo en el modelo de amenazas:** sin trabajo nuevo, pero cada servicio con red reimplementa la política y el DNS sigue fuera de la vista. Válida solo si el proxy no llega a tiempo para el Sprint 6.
- **nftables con conjuntos de IP resueltas por nombre:** las IP de un CDN cambian y se comparten entre clientes; filtrar por IP permite a cualquier otro sitio del mismo CDN.
- **Proxy que termina TLS (inspección):** ve el contenido de la persona; contradice la privacidad.

## Verificaciones pendientes

- Nombres reales del CDN de Hugging Face para la revisión fijada, desde varias regiones del CI: `curl -sIL <url del modelo> | grep -i '^location'`.
- Que el SNI se puede leer del `ClientHello` sin dependencias fuera de la lista aprobada.
