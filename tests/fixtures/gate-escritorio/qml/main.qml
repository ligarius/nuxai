// Interfaz de chat equivalente a ui/ (Tauri) para el gate de escritorio
// (#138): 20 mensajes y una respuesta de 300 fragmentos en streaming
// simulado, uno cada 10 ms. Imprime NUXAI-PRIMER-RENDER con la hora del
// primer cuadro dibujado.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: ventana
    width: 800
    height: 600
    visible: true
    title: "Nuxai · gate de escritorio"
    color: "#12141c"
    property bool dibujado: false
    onFrameSwapped: {
        if (!dibujado) {
            dibujado = true
            console.log("NUXAI-PRIMER-RENDER " + Date.now())
        }
    }

    ListModel { id: modelo }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        ListView {
            id: vista
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: modelo
            spacing: 8
            clip: true
            delegate: Rectangle {
                width: vista.width
                height: etiqueta.implicitHeight + 16
                radius: 8
                color: deUsuario ? "#2b3350" : "#1e2130"
                Text {
                    id: etiqueta
                    anchors.fill: parent
                    anchors.margins: 8
                    text: texto
                    color: "#e6e6eb"
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
            }
        }
        RowLayout {
            TextField { id: campo; Layout.fillWidth: true; Accessible.name: "Mensaje" }
            Button {
                text: "Enviar"
                onClicked: { if (campo.text) modelo.append({ texto: campo.text, deUsuario: true }); campo.text = "" }
            }
        }
    }

    property int n: 0
    Timer {
        id: reloj
        interval: 10
        repeat: true
        onTriggered: {
            var i = modelo.count - 1
            modelo.setProperty(i, "texto", modelo.get(i).texto + "palabra" + ventana.n + " ")
            vista.positionViewAtEnd()
            ventana.n += 1
            if (ventana.n >= 300) { stop(); ventana.title = "listo" }
        }
    }
    Component.onCompleted: {
        for (var i = 0; i < 20; i++)
            modelo.append({ texto: "Mensaje " + i + ": texto de ejemplo para llenar la conversación.", deUsuario: i % 2 === 0 })
        modelo.append({ texto: "", deUsuario: false })
        reloj.start()
    }
}
