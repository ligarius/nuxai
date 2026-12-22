#include "nucleo/sse.h"

namespace nuxai {

QList<QByteArray> SseParser::feed(const QByteArray& bytes) {
    QList<QByteArray> out;
    if (overflow_) return out;
    buffer_ += bytes;
    qsizetype pos;
    while ((pos = buffer_.indexOf('\n')) >= 0) {
        QByteArray line = buffer_.left(pos);
        buffer_.remove(0, pos + 1);
        if (line.endsWith('\r')) line.chop(1);
        if (line.isEmpty()) {
            if (hasData_) out.append(data_);
            data_.clear();
            hasData_ = false;
            continue;
        }
        if (line.startsWith(':')) continue;  // comentario
        if (line.startsWith("data:")) {
            QByteArray value = line.mid(5);
            if (value.startsWith(' ')) value.remove(0, 1);
            if (hasData_) data_ += '\n';
            data_ += value;
            hasData_ = true;
        }
        // Otros campos (event, id, retry) no los usa el gateway.
        if (data_.size() > kMaxEventBytes) {
            overflow_ = true;
            return out;
        }
    }
    if (buffer_.size() > kMaxEventBytes) overflow_ = true;
    return out;
}

}  // namespace nuxai
