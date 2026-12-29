// Cliente del AI Gateway por su socket Unix (ADR 0021): una petición de chat
// en streaming (SSE) a la vez. El id del modelo se pregunta al gateway
// (GET /v1/models) la primera vez, porque rechaza los que no anuncia. Los textos del modelo son datos: se entregan
// tal cual a la interfaz, que los muestra como texto plano (ADR 0033).
#pragma once

#include <QLocalSocket>
#include <QObject>
#include <QPair>
#include <QString>

#include "nucleo/http.h"
#include "nucleo/sse.h"

namespace nuxai {

class GatewayClient : public QObject {
    Q_OBJECT
public:
    // Mensajes de la conversación: (rol, contenido).
    using Messages = QList<QPair<QString, QString>>;

    GatewayClient(QString socketPath, QString token, QObject* parent = nullptr);

    void send(const Messages& messages, int maxTokens = 512);
    void cancel();
    bool busy() const { return busy_; }

signals:
    void fragment(const QString& text);
    void finished();
    // code: el del gateway ("model_not_installed", "engine_error", ...) o uno
    // propio ("connection_failed", "connection_closed", "invalid_response",
    // "model_not_found" si el gateway no anuncia ningún modelo).
    void failed(const QString& code, const QString& message);

private:
    enum class Phase { Models, Chat };
    void start(Phase phase, QByteArray request);
    void startChat();
    void modelsDone();
    void onConnected();
    void onReadyRead();
    void onDisconnected();
    void onSocketError(QLocalSocket::LocalSocketError error);
    void handleEvent(const QByteArray& data);
    void fail(const QString& code, const QString& message);
    void done();

    QString socketPath_;
    QString token_;
    QString model_;
    Messages messages_;
    int maxTokens_ = 0;
    Phase phase_ = Phase::Chat;
    QByteArray request_;
    QByteArray modelsBody_;
    // Un socket por petición: las señales de uno viejo no tocan al nuevo.
    QLocalSocket* socket_ = nullptr;
    HttpResponseParser http_;
    SseParser sse_;
    QByteArray errorBody_;
    bool busy_ = false;
};

}  // namespace nuxai
