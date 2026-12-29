#include "nucleo/http.h"

#include <QList>

namespace nuxai {

bool HttpResponseParser::fail(const QString& why) {
    state_ = State::Error;
    error_ = why;
    return false;
}

bool HttpResponseParser::parseHeaders(const QByteArray& head) {
    const QList<QByteArray> lines = head.split('\n');
    QByteArray first = lines.value(0).trimmed();
    if (!first.startsWith("HTTP/1.")) return fail(QStringLiteral("status line"));
    const QList<QByteArray> parts = first.split(' ');
    bool ok = false;
    status_ = parts.value(1).toInt(&ok);
    if (!ok || status_ < 100 || status_ > 599) return fail(QStringLiteral("status code"));
    bool chunked = false;
    qint64 length = -1;
    for (qsizetype i = 1; i < lines.size(); ++i) {
        const QByteArray line = lines.at(i).trimmed();
        const qsizetype colon = line.indexOf(':');
        if (colon <= 0) continue;
        const QByteArray name = line.left(colon).trimmed().toLower();
        const QByteArray value = line.mid(colon + 1).trimmed().toLower();
        if (name == "transfer-encoding" && value.contains("chunked")) chunked = true;
        if (name == "content-length") {
            length = value.toLongLong(&ok);
            if (!ok || length < 0 || length > kMaxBodyBytes) return fail(QStringLiteral("content-length"));
        }
    }
    if (chunked) {
        state_ = State::ChunkSize;
    } else if (length >= 0) {
        remaining_ = length;
        state_ = length == 0 ? State::Done : State::Length;
    } else {
        state_ = State::UntilClose;
    }
    return true;
}

bool HttpResponseParser::step() {
    switch (state_) {
        case State::Headers: {
            const qsizetype end = buffer_.indexOf("\r\n\r\n");
            if (end < 0) {
                if (buffer_.size() > kMaxHeaderBytes) return fail(QStringLiteral("headers too large"));
                return false;
            }
            if (end > kMaxHeaderBytes) return fail(QStringLiteral("headers too large"));
            const QByteArray head = buffer_.left(end);
            buffer_.remove(0, end + 4);
            return parseHeaders(head);
        }
        case State::ChunkSize: {
            const qsizetype end = buffer_.indexOf("\r\n");
            if (end < 0) {
                if (buffer_.size() > 64) return fail(QStringLiteral("chunk size"));
                return false;
            }
            QByteArray size = buffer_.left(end);
            buffer_.remove(0, end + 2);
            const qsizetype semi = size.indexOf(';');
            if (semi >= 0) size.truncate(semi);
            bool ok = false;
            remaining_ = size.trimmed().toLongLong(&ok, 16);
            if (!ok || remaining_ < 0 || remaining_ > kMaxBodyBytes) return fail(QStringLiteral("chunk size"));
            state_ = remaining_ == 0 ? State::Trailers : State::ChunkData;
            return true;
        }
        case State::ChunkData:
        case State::Length: {
            if (buffer_.isEmpty()) return false;
            const qsizetype n = qMin<qint64>(remaining_, buffer_.size());
            body_ += buffer_.left(n);
            total_ += n;
            buffer_.remove(0, n);
            remaining_ -= n;
            if (total_ > kMaxBodyBytes) return fail(QStringLiteral("body too large"));
            if (remaining_ == 0) state_ = state_ == State::ChunkData ? State::ChunkDataEnd : State::Done;
            return true;
        }
        case State::ChunkDataEnd: {
            if (buffer_.size() < 2) return false;
            if (!buffer_.startsWith("\r\n")) return fail(QStringLiteral("chunk end"));
            buffer_.remove(0, 2);
            state_ = State::ChunkSize;
            return true;
        }
        case State::Trailers: {
            const qsizetype end = buffer_.indexOf("\r\n");
            if (end < 0) return false;
            buffer_.remove(0, end + 2);
            if (end == 0) state_ = State::Done;
            return true;
        }
        case State::UntilClose: {
            if (buffer_.isEmpty()) return false;
            body_ += buffer_;
            total_ += buffer_.size();
            buffer_.clear();
            if (total_ > kMaxBodyBytes) return fail(QStringLiteral("body too large"));
            return false;
        }
        case State::Done:
        case State::Error:
            return false;
    }
    return false;
}

bool HttpResponseParser::feed(const QByteArray& bytes) {
    if (state_ == State::Error) return false;
    buffer_ += bytes;
    while (step()) {
    }
    return state_ != State::Error;
}

QByteArray HttpResponseParser::takeBody() {
    QByteArray out;
    out.swap(body_);
    return out;
}

void HttpResponseParser::connectionClosed() {
    if (state_ == State::UntilClose) state_ = State::Done;
}

}  // namespace nuxai
