// Asistente de Nuxai (#182, diseño E): empieza como lanzador (una línea para
// preguntar) y al enviar se abre como ventana con la conversación.
// El texto del modelo es un dato: se muestra siempre como texto plano
// (contrato de renderizado, ADR 0033); el motor QML no tiene red.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ApplicationWindow {
    id: raiz
    property string modo: "lanzador"
    readonly property var avisos: ({
        "cargando": qsTr("Cargando el modelo…"),
        "respondiendo": qsTr("Escribiendo…"),
        "sin-modelo": qsTr("No hay un modelo instalado. Instálalo con «nuxai-modelo instalar» en una terminal."),
        "sin-servicio": qsTr("El servicio de IA no responde. Prueba de nuevo en unos segundos."),
        "sin-acceso": qsTr("Tu cuenta no tiene acceso al servicio de IA (grupo nuxai)."),
        "error": qsTr("No se pudo completar la respuesta.")
    })

    title: qsTr("Asistente de Nuxai")
    visible: true
    width: 640
    height: modo === "lanzador" ? 64 : 520
    minimumWidth: 360
    color: "#16181d"

    function enviar() {
        if (entrada.text.trim().length === 0) return;
        if (!asistente.send(entrada.text)) return;
        modo = "ventana";
        entrada.text = "";
    }

    Component.onCompleted: asistente.refreshState()

    Shortcut {
        sequence: "Esc"
        onActivated: {
            if (asistente.state === "respondiendo" || asistente.state === "cargando") asistente.cancel();
            else raiz.close();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        ListView {
            id: lista
            objectName: "lista"
            visible: raiz.modo === "ventana"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 10
            model: asistente
            Accessible.role: Accessible.List
            Accessible.name: qsTr("Conversación")
            // Sigue la respuesta mientras crece, salvo que la persona haya
            // subido a leer algo anterior; vuelve a seguirla al bajar al final.
            property bool seguir: true
            onMovementEnded: seguir = atYEnd
            onCountChanged: if (seguir) positionViewAtEnd()
            onContentHeightChanged: if (seguir) positionViewAtEnd()
            delegate: Text {
                objectName: "mensaje"
                required property string rol
                required property string texto
                width: ListView.view.width
                text: texto
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: rol === "user" ? "#9fb7ff" : "#e6e6e6"
                font.pixelSize: 15
                Accessible.role: Accessible.StaticText
                Accessible.name: (rol === "user" ? qsTr("Tú: ") : qsTr("Asistente: ")) + texto
            }
        }

        Text {
            id: aviso
            objectName: "aviso"
            Layout.fillWidth: true
            visible: text.length > 0
            text: asistente.state === "error" && asistente.errorMessage.length > 0
                  ? raiz.avisos["error"] + " (" + asistente.errorMessage + ")"
                  : (raiz.avisos[asistente.state] || "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: "#f0c674"
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
        }

        TextField {
            id: entrada
            objectName: "entrada"
            Layout.fillWidth: true
            focus: true
            placeholderText: qsTr("Pregunta algo a la IA local…")
            enabled: asistente.state !== "sin-acceso"
            Accessible.name: qsTr("Pregunta")
            onAccepted: raiz.enviar()
        }
    }
}
