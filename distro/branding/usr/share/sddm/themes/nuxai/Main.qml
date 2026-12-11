// Pantalla de inicio de Nuxai, tema "Noche" (Sprint 2, mockup A; ADR 0010).
// Solo usa QtQuick y SddmComponents, que instala el paquete sddm: no hace
// falta ningún módulo QML más. Propiedades y señales de sddm 0.21:
// sddm.login(), sddm.powerOff(), sddm.reboot(), sddm.suspend(),
// sddm.canSuspend, loginFailed; userModel, sessionModel y config (theme.conf).
import QtQuick 2.0
import SddmComponents 2.0

Rectangle {
    id: raiz
    width: 1280
    height: 800
    color: "#0B1220"

    readonly property color acento: "#2DD4BF"
    readonly property color texto: "#E6EDF7"
    readonly property color tenue: "#94A3B8"
    readonly property color tarjeta: "#131C2E"
    readonly property color borde: "#2A3A55"

    TextConstants { id: textConstants }

    Connections {
        target: sddm
        function onLoginFailed() {
            contrasena.text = ""
            aviso.text = "Contraseña incorrecta. Inténtalo de nuevo."
            contrasena.focus = true
        }
    }

    // SDDM 0.21 no tiene opción de sesión por defecto: sin sesión recordada,
    // lastIndex vale 0 y la primera de la lista es "labwc" (no trae panel) o
    // una sesión X11, que Nuxai no usa (ADR 0010). Elegimos LXQt (Wayland)
    // salvo que la sesión recordada sea otra sesión Wayland.
    Repeater {
        id: sesiones
        model: sessionModel
        delegate: Item { property string ruta: String(model.file) }
    }

    function rutaSesion(i) {
        var item = (i >= 0 && i < sesiones.count) ? sesiones.itemAt(i) : null
        return item ? item.ruta : ""
    }

    function archivoSesion(i) {
        return rutaSesion(i).replace(/^.*\//, "")
    }

    function sesionInicial() {
        var recordada = rutaSesion(sessionModel.lastIndex)
        if (recordada.indexOf("/wayland-sessions/") >= 0
                && archivoSesion(sessionModel.lastIndex) !== "labwc.desktop")
            return sessionModel.lastIndex
        for (var i = 0; i < sesiones.count; i++)
            if (archivoSesion(i) === "lxqt-wayland.desktop")
                return i
        return Math.max(sessionModel.lastIndex, 0)
    }

    // Se elige al terminar de cargar, cuando el Repeater ya tiene todas las
    // sesiones. Ojo: SDDM 0.21 solo lista las sesiones Wayland si existe
    // /dev/dri; sin él queda la X11 y se respeta lastIndex.
    Component.onCompleted: {
        sesion.index = sesionInicial()
        console.log("nuxai-sddm: sesión inicial " + archivoSesion(sesion.index) + " (" + rutaSesion(sesion.index) + ")")
    }

    // "Locale" no está definido en el greeter (ReferenceError); 0 es el
    // formato largo (QLocale::LongFormat).
    function fechaLarga() {
        return Qt.locale().toString(new Date(), Qt.locale().dateFormat(0))
    }

    function entrar() {
        aviso.text = ""
        sddm.login(usuario.text, contrasena.text, sesion.index)
    }

    Image {
        anchors.fill: parent
        source: config.background
        fillMode: Image.PreserveAspectCrop
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: parent.height * 0.06
        spacing: 4
        Text {
            id: hora
            anchors.horizontalCenter: parent.horizontalCenter
            color: raiz.texto
            font.pixelSize: 64
            font.weight: Font.Light
            text: Qt.formatTime(new Date(), "HH:mm")
        }
        Text {
            id: fecha
            anchors.horizontalCenter: parent.horizontalCenter
            color: raiz.tenue
            font.pixelSize: 16
            text: raiz.fechaLarga()
        }
        Timer {
            interval: 1000; running: true; repeat: true
            onTriggered: {
                hora.text = Qt.formatTime(new Date(), "HH:mm")
                fecha.text = raiz.fechaLarga()
            }
        }
    }

    Rectangle {
        id: caja
        width: 400
        height: columna.height + 64
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 40
        radius: 18
        color: raiz.tarjeta
        border.color: "#26344D"

        Column {
            id: columna
            width: parent.width - 64
            anchors.centerIn: parent
            spacing: 14

            Rectangle {
                width: 88; height: 88; radius: 44
                anchors.horizontalCenter: parent.horizontalCenter
                color: "#1A2A40"
                border.color: raiz.acento
                border.width: 2
                Text {
                    anchors.centerIn: parent
                    color: raiz.texto
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                    text: usuario.text.length > 0 ? usuario.text.charAt(0).toUpperCase() : "?"
                }
            }

            Text { color: raiz.tenue; font.pixelSize: 12; text: "Usuario" }
            TextBox {
                id: usuario
                width: parent.width; height: 44
                text: userModel.lastUser
                font.pixelSize: 16
                color: "#0B1220"; textColor: raiz.texto
                borderColor: raiz.borde; focusColor: raiz.acento; hoverColor: raiz.acento
                radius: 10
                KeyNavigation.tab: contrasena
                Keys.onReturnPressed: contrasena.focus = true
            }

            Text { color: raiz.tenue; font.pixelSize: 12; text: "Contraseña" }
            PasswordBox {
                id: contrasena
                width: parent.width; height: 44
                font.pixelSize: 16
                color: "#0B1220"; textColor: raiz.texto
                borderColor: raiz.borde; focusColor: raiz.acento; hoverColor: raiz.acento
                radius: 10
                focus: true
                tooltipBG: raiz.tarjeta; tooltipFG: raiz.texto
                KeyNavigation.backtab: usuario
                KeyNavigation.tab: botonEntrar
                Keys.onReturnPressed: raiz.entrar()
                Keys.onEnterPressed: raiz.entrar()
            }

            Button {
                id: botonEntrar
                width: parent.width; height: 44
                text: "Entrar"
                radius: 10
                color: raiz.acento
                borderColor: raiz.acento
                textColor: "#0B1220"
                activeColor: "#5EEAD4"
                pressedColor: "#14B8A6"
                font.pixelSize: 15
                font.weight: Font.Bold
                onClicked: raiz.entrar()
                KeyNavigation.backtab: contrasena
            }

            Text {
                id: aviso
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: "#FCA5A5"
                font.pixelSize: 13
                text: ""
            }

            Row {
                spacing: 8
                anchors.horizontalCenter: parent.horizontalCenter
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    color: raiz.tenue; font.pixelSize: 12; text: "Sesión"
                }
                ComboBox {
                    id: sesion
                    width: 220; height: 30
                    model: sessionModel
                    index: sessionModel.lastIndex
                    color: "#0B1220"; textColor: raiz.texto
                    borderColor: raiz.borde; focusColor: raiz.acento; hoverColor: raiz.acento
                    menuColor: raiz.tarjeta
                    font.pixelSize: 12
                    arrowColor: "#0B1220"
                }
            }
        }
    }

    Row {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 28
        spacing: 10
        Image {
            width: 28; height: 28
            source: config.logo
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            color: raiz.texto
            font.pixelSize: 18
            font.weight: Font.DemiBold
            text: "Nuxai"
        }
    }

    Row {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 28
        spacing: 8
        Button {
            visible: sddm.canSuspend
            width: 110; height: 40
            text: "Suspender"
            radius: 10
            color: raiz.tarjeta; borderColor: raiz.borde; textColor: raiz.texto
            activeColor: "#1A2A40"; pressedColor: "#26344D"
            onClicked: sddm.suspend()
        }
        Button {
            width: 110; height: 40
            text: "Reiniciar"
            radius: 10
            color: raiz.tarjeta; borderColor: raiz.borde; textColor: raiz.texto
            activeColor: "#1A2A40"; pressedColor: "#26344D"
            onClicked: sddm.reboot()
        }
        Button {
            width: 110; height: 40
            text: "Apagar"
            radius: 10
            color: raiz.tarjeta; borderColor: raiz.borde; textColor: raiz.texto
            activeColor: "#1A2A40"; pressedColor: "#26344D"
            onClicked: sddm.powerOff()
        }
    }
}
