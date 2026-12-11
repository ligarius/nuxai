// Fondo animado ASCII "09 · Ojo" de Nuxai (issue #81).
// Superficie layer-shell bajo las ventanas, en toda la pantalla, que no
// recibe teclado ni clics (los clics siguen llegando al escritorio).
// Lo lanza nuxai-fondo:  qml6 main.qml -- --fps=8
import QtQuick
import QtQuick.Window
import org.kde.layershell 1.0 as LayerShell
import "ojo.js" as Ojo

Window {
    id: ventana

    property real t: 0
    property var lineas: Ojo.filas(0)
    property int fps: {
        var args = Qt.application.arguments;
        for (var i = 0; i < args.length; i++)
            if (args[i].indexOf("--fps=") === 0)
                return Math.max(1, Math.min(30, parseInt(args[i].substring(6)) || 8));
        return 8;
    }
    // Tamaño de letra para que las 48 filas y 164 columnas llenen la pantalla.
    readonly property int letra: Math.max(6, Math.floor(Math.min(height / Ojo.FILAS / 1.17, width / Ojo.COLUMNAS / 0.6)))

    title: "nuxai-fondo"
    color: "#0A0614"
    flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput | Qt.WindowDoesNotAcceptFocus
    LayerShell.Window.scope: "nuxai-fondo"
    LayerShell.Window.layer: LayerShell.Window.LayerBottom
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                               | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    visible: true

    Column {
        anchors.centerIn: parent
        opacity: 0.9
        Repeater {
            model: Ojo.FILAS
            Row {
                id: fila
                required property int index
                Repeater {
                    model: Ojo.TRAMOS
                    Text {
                        required property int index
                        text: ventana.lineas[fila.index].substr(index * Ojo.ANCHO_TRAMO, Ojo.ANCHO_TRAMO)
                        color: Ojo.color(fila.index, index)
                        font.family: "monospace"
                        font.pixelSize: ventana.letra
                        textFormat: Text.PlainText
                    }
                }
            }
        }
    }

    Timer {
        interval: Math.round(1000 / ventana.fps)
        running: true
        repeat: true
        onTriggered: {
            ventana.t += 1 / ventana.fps;
            ventana.lineas = Ojo.filas(ventana.t);
        }
    }
}
