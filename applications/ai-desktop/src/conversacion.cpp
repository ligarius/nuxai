#include "conversacion.h"

#include <QJsonDocument>
#include <QJsonObject>

namespace nuxai {

Conversation::Conversation(QString socketPath, QString token, QObject* parent)
    : QAbstractListModel(parent), socketPath_(socketPath), client_(std::move(socketPath), std::move(token)) {
    connect(&client_, &GatewayClient::fragment, this, &Conversation::onFragment);
    connect(&client_, &GatewayClient::finished, this, [this] {
        waitingFirstFragment_ = false;
        loadingPoll_.stop();
        setState(QStringLiteral("listo"));
    });
    connect(&client_, &GatewayClient::failed, this, &Conversation::onFailed);

    connect(&health_, &QLocalSocket::connected, this,
            [this] { health_.write("GET /health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"); });
    connect(&health_, &QLocalSocket::readyRead, this, &Conversation::onHealthRead);
    connect(&health_, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError e) {
        if (e == QLocalSocket::PeerClosedError) return;
        if (!client_.busy()) setState(QStringLiteral("sin-servicio"));
    });
    // Mientras se espera el primer fragmento se pregunta al gateway si el
    // motor está cargando, para decirlo en la ventana.
    loadingPoll_.setInterval(1000);
    connect(&loadingPoll_, &QTimer::timeout, this, &Conversation::refreshState);
}

int Conversation::rowCount(const QModelIndex& parent) const { return parent.isValid() ? 0 : int(messages_.size()); }

QVariant Conversation::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || index.row() >= messages_.size()) return {};
    const Message& m = messages_.at(index.row());
    if (role == RoleRole) return m.role;
    if (role == TextRole || role == Qt::DisplayRole) return m.text;
    return {};
}

QHash<int, QByteArray> Conversation::roleNames() const { return {{RoleRole, "rol"}, {TextRole, "texto"}}; }

void Conversation::setState(const QString& state, const QString& error) {
    if (state == state_ && error == errorMessage_) return;
    state_ = state;
    errorMessage_ = error;
    emit stateChanged();
}

void Conversation::setNoAccess() { setState(QStringLiteral("sin-acceso")); }

bool Conversation::send(const QString& text) {
    const QString pregunta = text.trimmed();
    if (pregunta.isEmpty() || client_.busy() || state_ == QLatin1String("sin-acceso")) return false;
    beginInsertRows({}, int(messages_.size()), int(messages_.size()) + 1);
    messages_.append({QStringLiteral("user"), pregunta});
    messages_.append({QStringLiteral("assistant"), QString()});
    endInsertRows();

    GatewayClient::Messages contexto;
    const qsizetype desde = qMax<qsizetype>(0, messages_.size() - 1 - kMaxContextMessages);
    for (qsizetype i = desde; i < messages_.size() - 1; ++i) {
        if (!messages_.at(i).text.isEmpty()) contexto.append({messages_.at(i).role, messages_.at(i).text});
    }
    waitingFirstFragment_ = true;
    setState(QStringLiteral("respondiendo"));
    loadingPoll_.start();
    client_.send(contexto);
    return true;
}

void Conversation::cancel() {
    if (!client_.busy()) return;
    client_.cancel();
    waitingFirstFragment_ = false;
    loadingPoll_.stop();
    if (!messages_.isEmpty() && messages_.last().role == QLatin1String("assistant") &&
        messages_.last().text.isEmpty()) {
        beginRemoveRows({}, int(messages_.size()) - 1, int(messages_.size()) - 1);
        messages_.removeLast();
        endRemoveRows();
    }
    setState(QStringLiteral("listo"));
}

void Conversation::refreshState() {
    // Sin token no hay nada que preguntar: /health no pide token y taparía
    // el aviso de acceso.
    if (state_ == QLatin1String("sin-acceso")) return;
    if (health_.state() != QLocalSocket::UnconnectedState) return;
    healthParser_ = HttpResponseParser();
    healthBody_.clear();
    health_.connectToServer(socketPath_);
}

void Conversation::onHealthRead() {
    if (!healthParser_.feed(health_.readAll())) {
        health_.abort();
        return;
    }
    healthBody_ += healthParser_.takeBody();
    if (!healthParser_.finished()) return;
    health_.abort();
    const QString engine = QJsonDocument::fromJson(healthBody_).object().value("engine_state").toString();
    if (client_.busy()) {
        if (waitingFirstFragment_) {
            setState(engine == QLatin1String("cargando") ? QStringLiteral("cargando") : QStringLiteral("respondiendo"));
        }
        return;
    }
    if (engine == QLatin1String("sin-modelo") || engine == QLatin1String("cargando") ||
        engine == QLatin1String("listo")) {
        setState(engine);
    } else {
        setState(QStringLiteral("sin-servicio"));
    }
}

void Conversation::onFragment(const QString& text) {
    if (messages_.isEmpty()) return;
    if (waitingFirstFragment_) {
        waitingFirstFragment_ = false;
        loadingPoll_.stop();
        setState(QStringLiteral("respondiendo"));
    }
    messages_.last().text += text;
    const QModelIndex i = index(int(messages_.size()) - 1);
    emit dataChanged(i, i, {TextRole});
}

void Conversation::onFailed(const QString& code, const QString& message) {
    waitingFirstFragment_ = false;
    loadingPoll_.stop();
    if (!messages_.isEmpty() && messages_.last().role == QLatin1String("assistant") &&
        messages_.last().text.isEmpty()) {
        beginRemoveRows({}, int(messages_.size()) - 1, int(messages_.size()) - 1);
        messages_.removeLast();
        endRemoveRows();
    }
    if (code == QLatin1String("model_not_installed")) {
        setState(QStringLiteral("sin-modelo"));
    } else if (code == QLatin1String("connection_failed")) {
        setState(QStringLiteral("sin-servicio"));
    } else {
        setState(QStringLiteral("error"), message);
    }
}

}  // namespace nuxai
