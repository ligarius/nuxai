// Asistente de escritorio de Nuxai (ADR 0033, #182). Habla con el AI Gateway
// por su socket Unix con el token de la sesión; no abre conexiones de red.
#include <QCommandLineParser>
#include <QFile>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>

#include "conversacion.h"
#include "nucleo/red_cerrada.h"

int main(int argc, char* argv[]) {
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("nuxai-asistente"));
    QGuiApplication::setDesktopFileName(QStringLiteral("nuxai-asistente"));

    QCommandLineParser args;
    args.addHelpOption();
    QCommandLineOption socket(QStringLiteral("socket"), QStringLiteral("Socket del gateway."), QStringLiteral("ruta"),
                              QStringLiteral("/run/nuxai/ai-core/gateway.sock"));
    QCommandLineOption tokenFile(QStringLiteral("token-file"), QStringLiteral("Archivo con el token de sesión."),
                                 QStringLiteral("ruta"), QStringLiteral("/run/nuxai/ai-core/token"));
    args.addOption(socket);
    args.addOption(tokenFile);
    args.process(app);

    QString token;
    QFile f(args.value(tokenFile));
    if (f.open(QIODevice::ReadOnly)) token = QString::fromUtf8(f.read(4096)).trimmed();

    nuxai::Conversation conversation(args.value(socket), token);
    if (token.isEmpty()) conversation.setNoAccess();

    QQmlApplicationEngine engine;
    nuxai::installClosedNetwork(&engine);
    engine.rootContext()->setContextProperty(QStringLiteral("asistente"), &conversation);
    QObject::connect(
        &engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); },
        Qt::QueuedConnection);
    engine.load(QUrl(QStringLiteral("qrc:/qt/qml/Nuxai/Asistente/Asistente.qml")));
    return QGuiApplication::exec();
}
