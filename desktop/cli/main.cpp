#include "schedule.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTextStream>

namespace {

QJsonValue classInfoToJson(const std::optional<hound::ClassInfo> &info)
{
    if (!info)
        return QJsonValue(QJsonValue::Null);
    QJsonObject obj;
    obj.insert(QStringLiteral("slot"), info->slot);
    obj.insert(QStringLiteral("subject"), info->subject);
    obj.insert(QStringLiteral("location"),
               info->location.isNull() ? QJsonValue(QJsonValue::Null)
                                       : QJsonValue(info->location));
    return obj;
}

int usage()
{
    QTextStream ts(stderr);
    ts << "usage: houndctl now <schedule.jsonc> [--at <ISO 8601 datetime>]\n";
    return 2;
}

} // namespace

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    const QStringList args = QCoreApplication::arguments().mid(1);
    if (args.size() < 2 || args.at(0) != QLatin1String("now"))
        return usage();

    const QString filePath = args.at(1);
    QDateTime at = QDateTime::currentDateTime();

    for (int i = 2; i < args.size(); ++i) {
        if (args.at(i) == QLatin1String("--at") && i + 1 < args.size()) {
            at = QDateTime::fromString(args.at(i + 1), Qt::ISODate);
            if (!at.isValid()) {
                QTextStream ts(stderr);
                ts << "invalid --at datetime: " << args.at(i + 1) << '\n';
                return 2;
            }
            ++i;
        } else {
            return usage();
        }
    }

    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream ts(stderr);
        ts << "cannot open " << filePath << ": " << file.errorString() << '\n';
        return 1;
    }

    hound::Schedule schedule;
    QString error;
    if (!hound::parseSchedule(QString::fromUtf8(file.readAll()), schedule, &error)) {
        QTextStream ts(stderr);
        ts << "failed to parse " << filePath << ": " << error << '\n';
        return 1;
    }

    const hound::CurrentAndNext result = hound::currentAndNext(schedule, at);

    QJsonObject root;
    root.insert(QStringLiteral("week"), result.week);
    root.insert(QStringLiteral("current"), classInfoToJson(result.current));
    root.insert(QStringLiteral("next"), classInfoToJson(result.next));

    QFile out;
    if (!out.open(stdout, QIODevice::WriteOnly))
        return 1;
    out.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    out.write("\n");
    return 0;
}
