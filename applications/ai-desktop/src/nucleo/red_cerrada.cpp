#include "nucleo/red_cerrada.h"

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QQmlEngine>
#include <QQmlNetworkAccessManagerFactory>
#include <QTimer>

namespace nuxai {
namespace {

// Respuesta que falla al instante, sin abrir ningún socket.
class DeniedReply : public QNetworkReply {
public:
    DeniedReply(QNetworkAccessManager::Operation op, const QNetworkRequest& request, QObject* parent)
        : QNetworkReply(parent) {
        setRequest(request);
        setUrl(request.url());
        setOperation(op);
        setError(QNetworkReply::ContentAccessDenied, QStringLiteral("network access is disabled"));
        open(QIODevice::ReadOnly);
        QTimer::singleShot(0, this, [this] {
            emit errorOccurred(QNetworkReply::ContentAccessDenied);
            setFinished(true);
            emit finished();
        });
    }
    void abort() override {}
    qint64 bytesAvailable() const override { return 0; }

protected:
    qint64 readData(char*, qint64) override { return -1; }
};

class ClosedNetworkManager : public QNetworkAccessManager {
public:
    using QNetworkAccessManager::QNetworkAccessManager;

protected:
    QNetworkReply* createRequest(Operation op, const QNetworkRequest& request, QIODevice*) override {
        return new DeniedReply(op, request, this);
    }
};

class ClosedNetworkFactory : public QQmlNetworkAccessManagerFactory {
public:
    QNetworkAccessManager* create(QObject* parent) override { return new ClosedNetworkManager(parent); }
};

}  // namespace

void installClosedNetwork(QQmlEngine* engine) {
    // QQmlEngine no toma posesión de la fábrica: una sola, sin estado, sirve a
    // todos los motores (create() puede llamarse desde otros hilos).
    static ClosedNetworkFactory factory;
    engine->setNetworkAccessManagerFactory(&factory);
}

}  // namespace nuxai
