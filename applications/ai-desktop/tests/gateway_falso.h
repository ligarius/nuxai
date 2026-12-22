// Gateway falso para las pruebas: responde por ruta ("/health",
// "/v1/chat/completions") con los bytes dados, partidos en trozos.
#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QObject>

class GatewayFalso : public QObject {
    Q_OBJECT
public:
    GatewayFalso(const QString& ruta, QHash<QByteArray, QList<QByteArray>> respuestas, QObject* padre = nullptr)
        : QObject(padre), respuestas_(std::move(respuestas)) {
        QLocalServer::removeServer(ruta);
        servidor_.listen(ruta);
        connect(&servidor_, &QLocalServer::newConnection, this, [this] {
            while (auto* s = servidor_.nextPendingConnection()) {
                auto* recibido = new QByteArray;
                connect(s, &QObject::destroyed, this, [recibido] { delete recibido; });
                connect(s, &QLocalSocket::disconnected, s, &QObject::deleteLater);
                connect(s, &QLocalSocket::readyRead, this, [this, s, recibido] {
                    *recibido += s->readAll();
                    const qsizetype fin = recibido->indexOf("\r\n\r\n");
                    if (fin < 0) return;
                    const QByteArray ruta = recibido->split(' ').value(1);
                    peticiones_.append(*recibido);
                    for (const auto& t : respuestas_.value(ruta)) {
                        s->write(t);
                        s->flush();
                    }
                    s->disconnectFromServer();
                });
            }
        });
    }
    // Una petición = línea de inicio + cabeceras + lo que llegó del cuerpo.
    QList<QByteArray> peticiones_;

private:
    QLocalServer servidor_;
    QHash<QByteArray, QList<QByteArray>> respuestas_;
};

// Respuesta de GET /v1/models con los ids dados (como services/ai-core).
inline QList<QByteArray> modelos(const QStringList& ids) {
    QJsonArray data;
    for (const auto& id : ids) data.append(QJsonObject{{"id", id}, {"object", "model"}});
    const QByteArray json =
        QJsonDocument(QJsonObject{{"object", "list"}, {"data", data}}).toJson(QJsonDocument::Compact);
    return {"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: " + QByteArray::number(json.size()) +
            "\r\n\r\n" + json};
}
