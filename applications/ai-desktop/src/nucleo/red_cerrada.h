// Contrato de renderizado (ADR 0033, #146): el motor QML del asistente no
// puede abrir ninguna conexión de red. Toda petición que QML intente hacer
// (imágenes, XMLHttpRequest, fuentes) termina en error sin salir del proceso.
#pragma once

class QQmlEngine;

namespace nuxai {

void installClosedNetwork(QQmlEngine* engine);

}  // namespace nuxai
