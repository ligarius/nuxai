// Conversación del asistente (#182): lista de mensajes para QML, estado del
// motor según el gateway y una petición en streaming a la vez.
#pragma once

#include <QAbstractListModel>
#include <QLocalSocket>
#include <QTimer>

#include "nucleo/cliente_gateway.h"
#include "nucleo/http.h"

namespace nuxai {

class Conversation : public QAbstractListModel {
    Q_OBJECT
    // listo, cargando, respondiendo, sin-modelo, sin-servicio, sin-acceso, error
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY stateChanged)
public:
    enum Roles { RoleRole = Qt::UserRole + 1, TextRole };
    // Mensajes que se mandan al modelo como contexto (los últimos).
    static constexpr int kMaxContextMessages = 20;

    Conversation(QString socketPath, QString token, QObject* parent = nullptr);

    int rowCount(const QModelIndex& parent = {}) const override;
    QVariant data(const QModelIndex& index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString state() const { return state_; }
    QString errorMessage() const { return errorMessage_; }
    // Sin token legible (la cuenta no está en el grupo nuxai).
    void setNoAccess();

    // Devuelve false si no se envió (vacío, ocupado o sin acceso): la
    // interfaz conserva entonces el borrador.
    Q_INVOKABLE bool send(const QString& text);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE void refreshState();

signals:
    void stateChanged();

private:
    struct Message {
        QString role;
        QString text;
    };
    void setState(const QString& state, const QString& error = {});
    void onHealthRead();
    void onFragment(const QString& text);
    void onFailed(const QString& code, const QString& message);

    QString socketPath_;
    GatewayClient client_;
    QList<Message> messages_;
    QString state_ = QStringLiteral("listo");
    QString errorMessage_;
    bool waitingFirstFragment_ = false;
    QLocalSocket health_;
    HttpResponseParser healthParser_;
    QByteArray healthBody_;
    QTimer loadingPoll_;
};

}  // namespace nuxai
