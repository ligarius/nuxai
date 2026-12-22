// Pruebas del núcleo del asistente (ADR 0033, #182): parser HTTP/SSE del
// cliente del gateway y la fábrica de red de QML que lo rechaza todo.
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QSignalSpy>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QTest>

#include "gateway_falso.h"
#include "nucleo/cliente_gateway.h"
#include "nucleo/http.h"
#include "nucleo/red_cerrada.h"
#include "nucleo/sse.h"

using namespace nuxai;

namespace {

QByteArray chunked(const QList<QByteArray>& trozos) {
    QByteArray out;
    for (const auto& t : trozos) {
        out += QByteArray::number(t.size(), 16) + "\r\n" + t + "\r\n";
    }
    out += "0\r\n\r\n";
    return out;
}

QByteArray delta(const QString& texto) {
    QJsonObject d{{"content", texto}};
    QJsonObject choice{{"index", 0}, {"delta", d}};
    QJsonObject o{{"choices", QJsonArray{choice}}};
    return "data: " + QJsonDocument(o).toJson(QJsonDocument::Compact) + "\n\n";
}

// Respuesta de GET /v1/models con los ids dados (como services/ai-core).
QList<QByteArray> modelos(const QStringList& ids) {
    QJsonArray data;
    for (const auto& id : ids) data.append(QJsonObject{{"id", id}, {"object", "model"}});
    const QByteArray json =
        QJsonDocument(QJsonObject{{"object", "list"}, {"data", data}}).toJson(QJsonDocument::Compact);
    return {"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(json.size()) +
            "\r\n\r\n" + json};
}

}  // namespace

class PruebaNucleo : public QObject {
    Q_OBJECT
private slots:
    void sse_trozos_partidos();
    void sse_ignora_comentarios_y_crlf();
    void http_chunked_partido();
    void http_limite_de_cabeceras();
    void cliente_stream_completo();
    void cliente_error_http_con_codigo();
    void cliente_error_dentro_del_stream();
    void cliente_corte_sin_done();
    void cliente_json_invalido();
    void cliente_envia_token_y_stream();
    void cliente_sin_modelos_anunciados();
    void cliente_modelos_sin_acceso();
    void qml_xhr_no_sale_a_la_red();
    void qml_imagen_remota_no_sale_a_la_red();
};

void PruebaNucleo::sse_trozos_partidos() {
    SseParser p;
    QStringList datos;
    const QByteArray todo =
        "data: uno\n\ndata: do"
        "s\n\ndata: [DONE]\n\n";
    for (char c : todo) {
        for (const auto& d : p.feed(QByteArray(1, c))) datos << QString::fromUtf8(d);
    }
    QCOMPARE(datos, (QStringList{"uno", "dos", "[DONE]"}));
}

void PruebaNucleo::sse_ignora_comentarios_y_crlf() {
    SseParser p;
    const auto d = p.feed(": comentario\r\n\r\nevent: x\r\ndata: hola\r\n\r\n");
    QCOMPARE(d.size(), 1);
    QCOMPARE(d.first(), QByteArray("hola"));
}

void PruebaNucleo::http_chunked_partido() {
    HttpResponseParser p;
    const QByteArray resp =
        "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n"
        "Transfer-Encoding: chunked\r\n\r\n" +
        chunked({"hola ", "mundo"});
    QByteArray cuerpo;
    for (char c : resp) {
        QVERIFY(p.feed(QByteArray(1, c)));
        cuerpo += p.takeBody();
    }
    QCOMPARE(p.status(), 200);
    QVERIFY(p.finished());
    QCOMPARE(cuerpo, QByteArray("hola mundo"));
}

void PruebaNucleo::http_limite_de_cabeceras() {
    HttpResponseParser p;
    QByteArray enorme = "HTTP/1.1 200 OK\r\nX: " + QByteArray(HttpResponseParser::kMaxHeaderBytes + 10, 'a');
    QVERIFY(!p.feed(enorme));
    QVERIFY(!p.error().isEmpty());
}

void PruebaNucleo::cliente_stream_completo() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    const QByteArray cuerpo = delta("La capital ") + delta("es Santiago.") + "data: [DONE]\n\n";
    QByteArray resp = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked({cuerpo});
    // En tres trozos de red, partiendo cabeceras y cuerpo.
    GatewayFalso gw(ruta, {{"/v1/models", modelos({"qwen3.5-2b"})},
                           {"/v1/chat/completions", {resp.left(20), resp.mid(20, 70), resp.mid(90)}}});
    GatewayClient c(ruta, "token-de-prueba");
    QSignalSpy frag(&c, &GatewayClient::fragment);
    QSignalSpy fin(&c, &GatewayClient::finished);
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fin.wait(5000));
    QCOMPARE(fallo.count(), 0);
    QString texto;
    for (const auto& a : frag) texto += a.at(0).toString();
    QCOMPARE(texto, QString("La capital es Santiago."));
}

void PruebaNucleo::cliente_error_http_con_codigo() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    const QByteArray json =
        R"({"error":{"message":"no hay modelo","type":"server_error","code":"model_not_installed"}})";
    GatewayFalso gw(ruta, {{"/v1/models", modelos({"qwen3.5-2b"})},
                           {"/v1/chat/completions",
                            {"HTTP/1.1 503 Service Unavailable\r\nContent-Length: " + QByteArray::number(json.size()) +
                             "\r\n\r\n" + json}}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("model_not_installed"));
}

void PruebaNucleo::cliente_error_dentro_del_stream() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    const QByteArray cuerpo = delta("algo") +
                              R"(data: {"error":{"message":"cortado","type":"server_error","code":"engine_error"}})"
                              "\n\n";
    GatewayFalso gw(ruta, {{"/v1/models", modelos({"qwen3.5-2b"})},
                           {"/v1/chat/completions",
                            {"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked({cuerpo})}}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    QSignalSpy fin(&c, &GatewayClient::finished);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("engine_error"));
    QCOMPARE(fin.count(), 0);
}

void PruebaNucleo::cliente_corte_sin_done() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    QByteArray resp = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n";
    resp += QByteArray::number(delta("hola").size(), 16) + "\r\n" + delta("hola") + "\r\n";
    GatewayFalso gw(ruta, {{"/v1/models", modelos({"qwen3.5-2b"})}, {"/v1/chat/completions", {resp}}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("connection_closed"));
}

void PruebaNucleo::cliente_json_invalido() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    GatewayFalso gw(ruta,
                    {{"/v1/models", modelos({"qwen3.5-2b"})},
                     {"/v1/chat/completions",
                      {"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked({"data: {no es json\n\n"})}}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("invalid_response"));
}

void PruebaNucleo::cliente_envia_token_y_stream() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    GatewayFalso gw(ruta,
                    {{"/v1/models", modelos({"qwen3.5-2b"})},
                     {"/v1/chat/completions",
                      {"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + chunked({"data: [DONE]\n\n"})}}});
    GatewayClient c(ruta, "token-de-prueba");
    QSignalSpy fin(&c, &GatewayClient::finished);
    c.send({{"user", "hola \"con\" comillas"}});
    QVERIFY(fin.wait(5000));
    // Primero pregunta el modelo (el gateway rechaza ids que no anuncia).
    QCOMPARE(gw.peticiones_.size(), 2);
    QVERIFY(gw.peticiones_.at(0).startsWith("GET /v1/models HTTP/1.1\r\n"));
    QVERIFY(gw.peticiones_.at(0).contains("\r\nAuthorization: Bearer token-de-prueba\r\n"));
    const QByteArray chat = gw.peticiones_.at(1);
    QVERIFY(chat.startsWith("POST /v1/chat/completions HTTP/1.1\r\n"));
    QVERIFY(chat.contains("\r\nAuthorization: Bearer token-de-prueba\r\n"));
    const auto o = QJsonDocument::fromJson(chat.mid(chat.indexOf("\r\n\r\n") + 4)).object();
    QCOMPARE(o.value("model").toString(), QString("qwen3.5-2b"));
    QCOMPARE(o.value("stream").toBool(), true);
    QCOMPARE(o.value("messages").toArray().at(0).toObject().value("content").toString(),
             QString("hola \"con\" comillas"));
    // La segunda vez usa el modelo ya conocido: una sola petición más.
    c.send({{"user", "otra"}});
    QVERIFY(fin.wait(5000));
    QCOMPARE(gw.peticiones_.size(), 3);
    QVERIFY(gw.peticiones_.at(2).startsWith("POST /v1/chat/completions "));
}

void PruebaNucleo::cliente_sin_modelos_anunciados() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    GatewayFalso gw(ruta, {{"/v1/models", modelos({})}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("model_not_found"));
    QCOMPARE(gw.peticiones_.size(), 1);
}

void PruebaNucleo::cliente_modelos_sin_acceso() {
    QTemporaryDir dir;
    const QString ruta = dir.filePath("gw.sock");
    const QByteArray json = R"({"error":{"message":"token","type":"invalid_request_error","code":"invalid_token"}})";
    GatewayFalso gw(
        ruta,
        {{"/v1/models",
          {"HTTP/1.1 401 Unauthorized\r\nContent-Length: " + QByteArray::number(json.size()) + "\r\n\r\n" + json}}});
    GatewayClient c(ruta, "t");
    QSignalSpy fallo(&c, &GatewayClient::failed);
    c.send({{"user", "hola"}});
    QVERIFY(fallo.wait(5000));
    QCOMPARE(fallo.first().at(0).toString(), QString("invalid_token"));
}

void PruebaNucleo::qml_xhr_no_sale_a_la_red() {
    QTcpServer espia;
    QVERIFY(espia.listen(QHostAddress::LocalHost));
    QQmlEngine motor;
    installClosedNetwork(&motor);
    QQmlComponent comp(&motor);
    const QByteArray qml =
        "import QtQml\nQtObject {\n property string estado: \"\"\n Component.onCompleted: {\n"
        "  var x = new XMLHttpRequest();\n"
        "  x.onreadystatechange = function() { if (x.readyState === 4) estado = \"fin:\" + x.status; };\n"
        "  x.open(\"GET\", \"http://127.0.0.1:" +
        QByteArray::number(espia.serverPort()) + "/\"); x.send(); } }\n";
    comp.setData(qml, QUrl("qrc:/prueba.qml"));
    std::unique_ptr<QObject> o(comp.create());
    QVERIFY2(o, qPrintable(comp.errorString()));
    QTRY_VERIFY_WITH_TIMEOUT(o->property("estado").toString().startsWith("fin:"), 5000);
    QCOMPARE(o->property("estado").toString(), QString("fin:0"));
    QVERIFY(!espia.waitForNewConnection(500));
}

void PruebaNucleo::qml_imagen_remota_no_sale_a_la_red() {
    QTcpServer espia;
    QVERIFY(espia.listen(QHostAddress::LocalHost));
    QQmlEngine motor;
    installClosedNetwork(&motor);
    QQmlComponent comp(&motor);
    const QByteArray qml =
        "import QtQuick\nImage { source: \"http://127.0.0.1:" + QByteArray::number(espia.serverPort()) + "/x.png\" }\n";
    comp.setData(qml, QUrl("qrc:/imagen.qml"));
    std::unique_ptr<QObject> o(comp.create());
    QVERIFY2(o, qPrintable(comp.errorString()));
    // Image.Error = 3.
    QTRY_COMPARE_WITH_TIMEOUT(o->property("status").toInt(), 3, 5000);
    QVERIFY(!espia.waitForNewConnection(500));
}

QTEST_MAIN(PruebaNucleo)
#include "prueba_nucleo.moc"
