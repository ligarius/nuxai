// Parser incremental de Server-Sent Events (solo el campo "data").
#pragma once

#include <QByteArray>
#include <QList>

namespace nuxai {

class SseParser {
public:
    // Límite de un evento: el gateway manda fragmentos pequeños; algo mayor es
    // una respuesta rota o maliciosa y se corta.
    static constexpr qsizetype kMaxEventBytes = 256 * 1024;

    // Devuelve los valores "data" de los eventos completos recibidos.
    QList<QByteArray> feed(const QByteArray& bytes);
    bool overflow() const { return overflow_; }

private:
    QByteArray buffer_;
    QByteArray data_;
    bool hasData_ = false;
    bool overflow_ = false;
};

}  // namespace nuxai
