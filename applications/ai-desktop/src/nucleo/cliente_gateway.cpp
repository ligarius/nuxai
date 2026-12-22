#include "nucleo/cliente_gateway.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>

namespace nuxai {

GatewayClient::GatewayClient(QString socketPath, QString token, QObject* parent)
    : QObject(parent), socketPath_(std::move(socketPath)), token_(std::move(token)) {}

void GatewayClient::send(const Messages& messages, int maxTokens) {
    if (busy_) return;
    messages_ = messages;
    maxTokens_ = maxTokens;
    busy_ = true;
    if (!model_.isEmpty()) {
        startChat();
        return;
    }
    start(Phase::Models, "GET /v1/models HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer " + token_.toUtf8() +
                             "\r\nAccept: application/json\r\nConnection: close\r\n\r\n");
}

void GatewayClient::startChat() {
    QJsonArray list;
    for (const auto& [role, content] : messages_) {
        list.append(QJsonObject{{"role", role}, {"content", content}});
    }
    const QJsonObject body{{"model", model_}, {"stream", true}, {"max_tokens", maxTokens_}, {"messages", list}};
    const QByteArray json = QJsonDocument(body).toJson(QJsonDocument::Compact);
    start(Phase::Chat,
          "POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\n"
          "Authorization: Bearer " +
              token_.toUtf8() +
              "\r\n"
              "Content-Type: application/json\r\nAccept: text/event-stream\r\nConnection: close\r\n"
              "Content-Length: " +
              QByteArray::number(json.size()) + "\r\n\r\n" + json);
}

void GatewayClient::start(Phase phase, QByteArray request) {
    if (socket_) {
        socket_->disconnect(this);
        socket_->abort();
        socket_->deleteLater();
    }
    phase_ = phase;
    request_ = std::move(request);
    http_ = HttpResponseParser();
    sse_ = SseParser();
    errorBody_.clear();
    modelsBody_.clear();
    socket_ = new QLocalSocket(this);
    connect(socket_, &QLocalSocket::connected, this, &GatewayClient::onConnected);
    connect(socket_, &QLocalSocket::readyRead, this, &GatewayClient::onReadyRead);
    connect(socket_, &QLocalSocket::disconnected, this, &GatewayClient::onDisconnected);
    connect(socket_, &QLocalSocket::errorOccurred, this, &GatewayClient::onSocketError);
    socket_->connectToServer(socketPath_);
}

void GatewayClient::cancel() {
    if (!busy_) return;
    busy_ = false;
    socket_->abort();
}

void GatewayClient::onConnected() { socket_->write(request_); }

void GatewayClient::modelsDone() {
    const QJsonArray data = QJsonDocument::fromJson(modelsBody_).object().value("data").toArray();
    const QString id = data.at(0).toObject().value("id").toString();
    if (id.isEmpty()) {
        fail(QStringLiteral("model_not_found"), QStringLiteral("the gateway lists no models"));
        return;
    }
    model_ = id;
    startChat();
}

void GatewayClient::onReadyRead() {
    if (!busy_) return;
    if (!http_.feed(socket_->readAll())) {
        fail(QStringLiteral("invalid_response"), http_.error());
        return;
    }
    if (!http_.headersDone()) return;
    const QByteArray body = http_.takeBody();
    if (http_.status() != 200) {
        errorBody_ += body;
        if (http_.finished()) onDisconnected();
        return;
    }
    if (phase_ == Phase::Models) {
        modelsBody_ += body;
        if (modelsBody_.size() > HttpResponseParser::kMaxBodyBytes) {
            fail(QStringLiteral("invalid_response"), QStringLiteral("model list too large"));
        } else if (http_.finished()) {
            modelsDone();
        }
        return;
    }
    for (const QByteArray& data : sse_.feed(body)) {
        if (!busy_) return;
        handleEvent(data);
    }
    if (busy_ && sse_.overflow()) fail(QStringLiteral("invalid_response"), QStringLiteral("event too large"));
}

void GatewayClient::handleEvent(const QByteArray& data) {
    if (data == "[DONE]") {
        done();
        return;
    }
    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        fail(QStringLiteral("invalid_response"), QStringLiteral("event is not JSON"));
        return;
    }
    const QJsonObject obj = doc.object();
    if (obj.contains("error")) {
        const QJsonObject e = obj.value("error").toObject();
        fail(e.value("code").toString(QStringLiteral("engine_error")), e.value("message").toString());
        return;
    }
    const QString text =
        obj.value("choices").toArray().at(0).toObject().value("delta").toObject().value("content").toString();
    if (!text.isEmpty()) emit fragment(text);
}

void GatewayClient::onDisconnected() {
    if (!busy_) return;
    http_.connectionClosed();
    if (http_.headersDone() && http_.status() != 200) {
        errorBody_ += http_.takeBody();
        const QJsonObject e = QJsonDocument::fromJson(errorBody_).object().value("error").toObject();
        const QString code = e.value("code").toString();
        fail(code.isEmpty() ? QStringLiteral("http_%1").arg(http_.status()) : code, e.value("message").toString());
        return;
    }
    if (phase_ == Phase::Models && http_.headersDone() && http_.finished()) {
        modelsBody_ += http_.takeBody();
        modelsDone();
        return;
    }
    fail(QStringLiteral("connection_closed"), QStringLiteral("the gateway closed the connection"));
}

void GatewayClient::onSocketError(QLocalSocket::LocalSocketError error) {
    if (!busy_ || error == QLocalSocket::PeerClosedError) return;
    fail(QStringLiteral("connection_failed"), socket_->errorString());
}

void GatewayClient::fail(const QString& code, const QString& message) {
    if (!busy_) return;
    busy_ = false;
    socket_->abort();
    // Si el modelo cambió (otro instalado), se vuelve a preguntar la próxima vez.
    if (code == QLatin1String("model_not_found")) model_.clear();
    emit failed(code, message);
}

void GatewayClient::done() {
    busy_ = false;
    socket_->abort();
    emit finished();
}

}  // namespace nuxai
