#include "jsonc.h"

namespace hound {

static QString stripComments(const QString &input, QString *error)
{
    QString out;
    out.reserve(input.size());

    const qsizetype n = input.size();
    qsizetype i = 0;
    bool inString = false;

    while (i < n) {
        const QChar c = input[i];

        if (inString) {
            out.append(c);
            if (c == u'\\' && i + 1 < n) {
                out.append(input[i + 1]);
                i += 2;
                continue;
            }
            if (c == u'"')
                inString = false;
            ++i;
            continue;
        }

        if (c == u'"') {
            inString = true;
            out.append(c);
            ++i;
            continue;
        }

        if (c == u'/' && i + 1 < n && input[i + 1] == u'/') {
            while (i < n && input[i] != u'\n')
                ++i;
            continue;
        }

        if (c == u'/' && i + 1 < n && input[i + 1] == u'*') {
            i += 2;
            while (i + 1 < n && !(input[i] == u'*' && input[i + 1] == u'/'))
                ++i;
            if (i + 1 >= n) {
                if (error)
                    *error = QStringLiteral("unterminated block comment");
                return QString();
            }
            i += 2;
            continue;
        }

        out.append(c);
        ++i;
    }

    return out;
}

static QString stripTrailingCommas(const QString &input)
{
    QString out;
    out.reserve(input.size());

    const qsizetype n = input.size();
    bool inString = false;

    for (qsizetype i = 0; i < n; ++i) {
        const QChar c = input[i];

        if (inString) {
            out.append(c);
            if (c == u'\\' && i + 1 < n) {
                out.append(input[i + 1]);
                ++i;
            } else if (c == u'"') {
                inString = false;
            }
            continue;
        }

        if (c == u'"') {
            inString = true;
            out.append(c);
            continue;
        }

        if (c == u',') {
            qsizetype j = i + 1;
            while (j < n && input[j].isSpace())
                ++j;
            if (j < n && (input[j] == u'}' || input[j] == u']'))
                continue; // 尾逗号，丢弃
        }

        out.append(c);
    }

    return out;
}

QString stripJsonc(const QString &input, QString *error)
{
    const QString noComments = stripComments(input, error);
    if (noComments.isNull() && error != nullptr && !error->isNull())
        return QString();
    return stripTrailingCommas(noComments);
}

} // namespace hound
