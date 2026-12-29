// Pruebas de la conversación y de la ventana QML del asistente (#182):
// estados del motor, streaming en la lista de mensajes y contrato de
// renderizado (texto plano, ninguna petición de red desde QML).
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QTest>

#include "conversacion.h"
#include "gateway_falso.h"
#include "nucleo/red_cerrada.h"

using namespace nuxai;

namespace {

QByteArray chunked(const QList<QByteArray>& trozos) {
    QByteArray out;
    for (const auto& t : trozos) out += QByteArray::number(t.size(), 16) + "\r\n" + t + "\r\n";
    return out + "0\r\n\r\n";
}

QByteArray delta(const QString& texto) {
    const QJsonObject o{{"choices", QJsonArray{QJsonObject{{"index", 0}, {"delta", QJsonObject{{"content", texto}}}}}}};
    return "data: " + QJsonDocument(o).toJson(QJsonDocument::Compact) + "\n\n";
}

QList<QByteArray> stream(const QList<QString>& partes) {
    QByteArray cuerpo;
    for (const auto& p : partes) cuerpo += delta(p);
    cuerpo += "data: [DONE]\n\n";
    return {"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked({cuerpo})};
}

QList<QByteArray> salud(const QByteArray& estado) {
    const QByteArray json = R"({"status":"ok","engine":"llama.cpp","engine_state":")" + estado + "\"}";
    return {"HTTP/1.1 200 OK\r\nContent-Length: " + QByteArray::number(json.size()) + "\r\n\r\n" + json};
}

QString textoDe(const Conversation& c, int fila) { return c.data(c.index(fila), Conversation::TextRole).toString(); }

}  // namespace

class PruebaVentana : public QObject {
    Q_OBJECT
private slots:
    void estado_inicial_desde_health();
    void sin_modelo_desde_health();
    void enviar_construye_la_respuesta_en_streaming();
    void sin_modelo_al_enviar();
    void sin_servicio();
    void ventana_texto_plano_y_sin_red();
    void sin_acceso_no_lo_borra_health();
    void borrador_se_guarda_si_esta_ocupado();
    void respuesta_larga_queda_a_la_vista();
};

void PruebaVentana::estado_inicial_desde_health() {
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")}});
    Conversation c(dir.filePath("gw.sock"), "t");
    QSignalSpy cambio(&c, &Conversation::stateChanged);
    c.refreshState();
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("listo"), 5000);
}

void PruebaVentana::sin_modelo_desde_health() {
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("sin-modelo")}});
    Conversation c(dir.filePath("gw.sock"), "t");
    c.refreshState();
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("sin-modelo"), 5000);
}

void PruebaVentana::enviar_construye_la_respuesta_en_streaming() {
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")},
                                              {"/v1/models", modelos({"qwen3.5-2b"})},
                                              {"/v1/chat/completions", stream({"La capital ", "es Santiago."})}});
    Conversation c(dir.filePath("gw.sock"), "t");
    c.send("¿Capital de Chile?");
    QCOMPARE(c.rowCount(), 2);
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("listo"), 5000);
    QCOMPARE(c.data(c.index(0), Conversation::RoleRole).toString(), QString("user"));
    QCOMPARE(textoDe(c, 0), QString("¿Capital de Chile?"));
    QCOMPARE(c.data(c.index(1), Conversation::RoleRole).toString(), QString("assistant"));
    QCOMPARE(textoDe(c, 1), QString("La capital es Santiago."));
}

void PruebaVentana::sin_modelo_al_enviar() {
    QTemporaryDir dir;
    const QByteArray json =
        R"({"error":{"message":"no hay modelo","type":"server_error","code":"model_not_installed"}})";
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("sin-modelo")},
                                              {"/v1/models", modelos({"qwen3.5-2b"})},
                                              {"/v1/chat/completions",
                                               {"HTTP/1.1 503 Service Unavailable\r\nContent-Length: " +
                                                QByteArray::number(json.size()) + "\r\n\r\n" + json}}});
    Conversation c(dir.filePath("gw.sock"), "t");
    c.send("hola");
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("sin-modelo"), 5000);
    // Queda la pregunta; la respuesta vacía se quita.
    QCOMPARE(c.rowCount(), 1);
}

void PruebaVentana::sin_servicio() {
    QTemporaryDir dir;
    Conversation c(dir.filePath("no-existe.sock"), "t");
    c.refreshState();
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("sin-servicio"), 5000);
}

void PruebaVentana::ventana_texto_plano_y_sin_red() {
    QTcpServer espia;
    QVERIFY(espia.listen(QHostAddress::LocalHost));
    const QString url = QString("http://127.0.0.1:%1/x.png").arg(espia.serverPort());
    // Respuesta hostil: HTML con imagen remota, imagen Markdown y CSS.
    const QString hostil = QString("<img src=\"%1\"> ![x](%1) <style>@import url(%1)</style>").arg(url);
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")},
                                              {"/v1/models", modelos({"qwen3.5-2b"})},
                                              {"/v1/chat/completions", stream({hostil})}});
    Conversation c(dir.filePath("gw.sock"), "t");

    QQmlApplicationEngine motor;
    installClosedNetwork(&motor);
    motor.rootContext()->setContextProperty("asistente", &c);
    motor.load(QUrl("qrc:/qt/qml/Nuxai/Asistente/Asistente.qml"));
    QCOMPARE(motor.rootObjects().size(), 1);
    auto* ventana = qobject_cast<QQuickWindow*>(motor.rootObjects().first());
    QVERIFY(ventana);
    QCOMPARE(ventana->property("modo").toString(), QString("lanzador"));

    auto* entrada = ventana->findChild<QQuickItem*>("entrada");
    QVERIFY(entrada);
    entrada->setProperty("text", "hola");
    QMetaObject::invokeMethod(ventana, "enviar");
    QCOMPARE(ventana->property("modo").toString(), QString("ventana"));
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("listo"), 5000);
    QCOMPARE(textoDe(c, 1), hostil);

    // Cada mensaje se muestra como texto plano (Text.PlainText = 0).
    // Los delegados son hijos visuales del contentItem de la lista.
    auto* lista = ventana->findChild<QQuickItem*>("lista");
    QVERIFY(lista);
    auto mensajes = [lista] {
        QList<QQuickItem*> out;
        auto* contenido = lista->property("contentItem").value<QQuickItem*>();
        for (auto* hijo : contenido->childItems()) {
            if (hijo->objectName() == QLatin1String("mensaje")) out << hijo;
        }
        return out;
    };
    QTRY_COMPARE_WITH_TIMEOUT(mensajes().size(), 2, 5000);
    for (auto* m : mensajes()) QCOMPARE(m->property("textFormat").toInt(), 0);
    QCOMPARE(mensajes().at(1)->property("text").toString(), hostil);
    QVERIFY(!espia.waitForNewConnection(1000));
}

void PruebaVentana::sin_acceso_no_lo_borra_health() {
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")}});
    Conversation c(dir.filePath("gw.sock"), "");
    c.setNoAccess();
    c.refreshState();
    QTest::qWait(500);
    QCOMPARE(c.state(), QString("sin-acceso"));
    QCOMPARE(gw.peticiones_.size(), 0);
}

void PruebaVentana::borrador_se_guarda_si_esta_ocupado() {
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")},
                                              {"/v1/models", modelos({"qwen3.5-2b"})},
                                              {"/v1/chat/completions", stream({"ok"})}});
    Conversation c(dir.filePath("gw.sock"), "t");
    QQmlApplicationEngine motor;
    installClosedNetwork(&motor);
    motor.rootContext()->setContextProperty("asistente", &c);
    motor.load(QUrl("qrc:/qt/qml/Nuxai/Asistente/Asistente.qml"));
    auto* ventana = qobject_cast<QQuickWindow*>(motor.rootObjects().value(0));
    QVERIFY(ventana);
    auto* entrada = ventana->findChild<QQuickItem*>("entrada");
    QVERIFY(entrada);
    entrada->setProperty("text", "primera");
    QMetaObject::invokeMethod(ventana, "enviar");
    QCOMPARE(entrada->property("text").toString(), QString());
    // Mientras responde, la segunda pregunta no se envía ni se pierde.
    entrada->setProperty("text", "segunda");
    QMetaObject::invokeMethod(ventana, "enviar");
    QCOMPARE(entrada->property("text").toString(), QString("segunda"));
    QCOMPARE(c.rowCount(), 2);
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("listo"), 5000);
}

void PruebaVentana::respuesta_larga_queda_a_la_vista() {
    QStringList trozos;
    for (int i = 0; i < 80; ++i) trozos << QString("línea %1\n").arg(i);
    QTemporaryDir dir;
    GatewayFalso gw(dir.filePath("gw.sock"), {{"/health", salud("listo")},
                                              {"/v1/models", modelos({"qwen3.5-2b"})},
                                              {"/v1/chat/completions", stream(trozos)}});
    Conversation c(dir.filePath("gw.sock"), "t");
    QQmlApplicationEngine motor;
    installClosedNetwork(&motor);
    motor.rootContext()->setContextProperty("asistente", &c);
    motor.load(QUrl("qrc:/qt/qml/Nuxai/Asistente/Asistente.qml"));
    auto* ventana = qobject_cast<QQuickWindow*>(motor.rootObjects().value(0));
    QVERIFY(ventana);
    auto* entrada = ventana->findChild<QQuickItem*>("entrada");
    auto* lista = ventana->findChild<QQuickItem*>("lista");
    QVERIFY(entrada && lista);
    entrada->setProperty("text", "dame 80 líneas");
    QMetaObject::invokeMethod(ventana, "enviar");
    QTRY_COMPARE_WITH_TIMEOUT(c.state(), QString("listo"), 5000);
    // La respuesta es más alta que la lista y su final debe verse.
    QTRY_VERIFY_WITH_TIMEOUT(lista->property("contentHeight").toReal() > lista->height(), 2000);
    QTRY_VERIFY_WITH_TIMEOUT(lista->property("atYEnd").toBool(), 2000);
}

QTEST_MAIN(PruebaVentana)
#include "prueba_ventana.moc"
