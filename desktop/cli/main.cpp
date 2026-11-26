#include "schedule.h"
#include "schedule_file.h"
#include "sync.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStringList>
#include <QTextStream>

namespace {

QJsonValue classInfoToJson(const std::optional<hound::ClassInfo> &info)
{
    if (!info)
        return QJsonValue(QJsonValue::Null);
    QJsonObject obj;
    obj.insert(QStringLiteral("slot"), info->slot);
    obj.insert(QStringLiteral("slotName"), info->slotName);
    obj.insert(QStringLiteral("blockStart"), info->blockStart);
    obj.insert(QStringLiteral("span"), info->span);
    obj.insert(QStringLiteral("subject"), info->subject);
    obj.insert(QStringLiteral("location"),
               info->location.isNull() ? QJsonValue(QJsonValue::Null)
                                       : QJsonValue(info->location));
    return obj;
}

QJsonValue breakInfoToJson(const std::optional<hound::BreakInfo> &info)
{
    if (!info)
        return QJsonValue(QJsonValue::Null);
    QJsonObject obj;
    obj.insert(QStringLiteral("id"), info->id);
    obj.insert(QStringLiteral("name"), info->name);
    obj.insert(QStringLiteral("start"), info->start.toString(QStringLiteral("HH:mm")));
    obj.insert(QStringLiteral("end"), info->end.toString(QStringLiteral("HH:mm")));
    return obj;
}

int usage()
{
    QTextStream ts(stderr);
    ts << "usage:\n"
       << "  houndctl now [schedule.jsonc] [--at <ISO 8601 datetime>] [--layout <id>]\n"
       << "  houndctl sync [schedule.jsonc] [--settings <sync.jsonc>] "
          "[--upload|--download] [--json]\n";
    return 2;
}

QString outcomeName(hound::SyncResult::Outcome outcome)
{
    switch (outcome) {
    case hound::SyncResult::Outcome::Noop:
        return QStringLiteral("noop");
    case hound::SyncResult::Outcome::Uploaded:
        return QStringLiteral("uploaded");
    case hound::SyncResult::Outcome::Downloaded:
        return QStringLiteral("downloaded");
    }
    return QStringLiteral("unknown");
}

int runNow(const QStringList &args)
{
    QString filePath;
    QDateTime at = QDateTime::currentDateTime();
    QString layoutId;

    for (int i = 0; i < args.size(); ++i) {
        if (args.at(i) == QLatin1String("--at") && i + 1 < args.size()) {
            at = QDateTime::fromString(args.at(i + 1), Qt::ISODate);
            if (!at.isValid()) {
                QTextStream(stderr) << "invalid --at datetime: " << args.at(i + 1) << '\n';
                return 2;
            }
            ++i;
        } else if (args.at(i) == QLatin1String("--layout") && i + 1 < args.size()) {
            layoutId = args.at(i + 1);
            ++i;
        } else if (args.at(i).startsWith(QLatin1Char('-'))) {
            return usage();
        } else if (filePath.isEmpty()) {
            filePath = args.at(i);
        } else {
            return usage();
        }
    }
    filePath = hound::resolveSchedulePath(filePath);

    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        QTextStream(stderr) << "cannot open " << filePath << ": " << file.errorString() << '\n';
        return 1;
    }

    hound::Schedule schedule;
    QString error;
    if (!hound::parseSchedule(QString::fromUtf8(file.readAll()), schedule, &error)) {
        QTextStream(stderr) << "failed to parse " << filePath << ": " << error << '\n';
        return 1;
    }

    if (!layoutId.isEmpty() && !schedule.timeLayouts.contains(layoutId)) {
        QTextStream(stderr) << "unknown layout: " << layoutId << '\n';
        return 1;
    }

    const hound::CurrentAndNext result = hound::currentAndNext(schedule, at, layoutId);

    QJsonObject root;
    root.insert(QStringLiteral("week"), result.week);
    root.insert(QStringLiteral("current"), classInfoToJson(result.current));
    root.insert(QStringLiteral("currentBreak"), breakInfoToJson(result.currentBreak));
    root.insert(QStringLiteral("next"), classInfoToJson(result.next));

    QFile out;
    if (!out.open(stdout, QIODevice::WriteOnly))
        return 1;
    out.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    out.write("\n");
    return 0;
}

int runSync(const QStringList &args)
{
    QString filePath;
    QString settingsPath;
    hound::SyncForce force = hound::SyncForce::None;
    bool jsonOutput = false;

    for (int i = 0; i < args.size(); ++i) {
        const QString arg = args.at(i);
        if (arg == QLatin1String("--settings") && i + 1 < args.size()) {
            settingsPath = args.at(++i);
        } else if (arg == QLatin1String("--upload")) {
            if (force != hound::SyncForce::None) {
                QTextStream(stderr) << "--upload and --download cannot be combined\n";
                return 2;
            }
            force = hound::SyncForce::Upload;
        } else if (arg == QLatin1String("--download")) {
            if (force != hound::SyncForce::None) {
                QTextStream(stderr) << "--upload and --download cannot be combined\n";
                return 2;
            }
            force = hound::SyncForce::Download;
        } else if (arg == QLatin1String("--json")) {
            jsonOutput = true;
        } else if (arg.startsWith(QLatin1Char('-'))) {
            return usage();
        } else if (filePath.isEmpty()) {
            filePath = arg;
        } else {
            return usage();
        }
    }

    filePath = hound::resolveSchedulePath(filePath);
    settingsPath = hound::resolveSyncSettingsPath(filePath, settingsPath);
    const QString password = qEnvironmentVariable("HOUNDCLASSTABLE_WEBDAV_PASSWORD");

    hound::ScheduleSyncService service(
        hound::ScheduleFileStore(filePath),
        hound::SyncSettingsStore(settingsPath),
        password);

    hound::SyncFailure failure;
    const auto result = service.sync(force, &failure);
    if (!result) {
        if (failure.kind == hound::SyncErrorKind::Conflict) {
            QTextStream(stderr)
                << "sync conflict: both sides changed; use --upload or --download\n";
        } else {
            QTextStream(stderr) << "sync failed: " << failure.message << '\n';
        }
        return 1;
    }

    if (jsonOutput) {
        QJsonObject root;
        root.insert(QStringLiteral("outcome"), outcomeName(result->outcome));
        root.insert(QStringLiteral("hash"), result->hash);
        QFile out;
        if (!out.open(stdout, QIODevice::WriteOnly))
            return 1;
        out.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
        out.write("\n");
    } else {
        QTextStream(stdout) << outcomeName(result->outcome) << '\n';
    }
    return 0;
}

} // namespace

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    const QStringList args = QCoreApplication::arguments().mid(1);
    if (args.isEmpty())
        return usage();

    const QString command = args.first();
    if (command == QLatin1String("now"))
        return runNow(args.mid(1));
    if (command == QLatin1String("sync"))
        return runSync(args.mid(1));

    QTextStream(stderr) << "unknown command: " << command << '\n';
    return usage();
}
