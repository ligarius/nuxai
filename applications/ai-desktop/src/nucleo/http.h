// Parser incremental de una respuesta HTTP/1.1 (cuerpo chunked, con
// Content-Length o hasta el cierre). Solo para hablar con el gateway local.
#pragma once

#include <QByteArray>
#include <QString>

namespace nuxai {

class HttpResponseParser {
public:
    static constexpr qsizetype kMaxHeaderBytes = 16 * 1024;
    static constexpr qsizetype kMaxBodyBytes = 8 * 1024 * 1024;

    // false si la respuesta está mal formada o supera los límites (ver error()).
    bool feed(const QByteArray& bytes);
    // Lo que llegó del cuerpo desde la última llamada.
    QByteArray takeBody();
    // Al cerrarse la conexión: un cuerpo "hasta el cierre" termina ahí.
    void connectionClosed();

    bool headersDone() const { return state_ != State::Headers; }
    bool finished() const { return state_ == State::Done; }
    int status() const { return status_; }
    QString error() const { return error_; }

private:
    enum class State { Headers, ChunkSize, ChunkData, ChunkDataEnd, Trailers, Length, UntilClose, Done, Error };
    bool fail(const QString& why);
    bool parseHeaders(const QByteArray& head);
    bool step();

    State state_ = State::Headers;
    QByteArray buffer_;
    QByteArray body_;
    qsizetype total_ = 0;
    qint64 remaining_ = 0;
    int status_ = 0;
    QString error_;
};

}  // namespace nuxai
