#include "schedule_file.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>
#include <QStandardPaths>

#include <utility>

namespace hound {

namespace {

QString environmentPath(const char *name)
{
    return qEnvironmentVariable(name).trimmed();
}

} // namespace

QString defaultSchedulePath()
{
#if defined(Q_OS_WIN)
    QString base = environmentPath("APPDATA");
    if (base.isEmpty())
        base = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    return QDir(base).filePath(QStringLiteral("HoundClassTable/schedule.jsonc"));
#elif defined(Q_OS_MACOS)
    return QDir(QDir::homePath())
        .filePath(QStringLiteral("Library/Application Support/HoundClassTable/schedule.jsonc"));
#else
    QString base = environmentPath("XDG_CONFIG_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.config");
    return QDir(base).filePath(QStringLiteral("houndclasstable/schedule.jsonc"));
#endif
}

QString resolveSchedulePath(const QString &explicitPath)
{
    if (!explicitPath.trimmed().isEmpty())
        return QDir::cleanPath(explicitPath);
    const QString fromEnvironment = environmentPath("HOUNDCLASSTABLE_FILE");
    if (!fromEnvironment.isEmpty())
        return QDir::cleanPath(fromEnvironment);
    return QDir::cleanPath(defaultSchedulePath());
}

QString defaultSyncSettingsPath(const QString &schedulePath)
{
    return QDir(QFileInfo(schedulePath).absolutePath()).filePath(QStringLiteral("sync.jsonc"));
}

QString resolveSyncSettingsPath(const QString &schedulePath, const QString &explicitPath)
{
    if (!explicitPath.trimmed().isEmpty())
        return QDir::cleanPath(explicitPath);
    const QString fromEnvironment = environmentPath("HOUNDCLASSTABLE_SYNC_FILE");
    if (!fromEnvironment.isEmpty())
        return QDir::cleanPath(fromEnvironment);
    return defaultSyncSettingsPath(schedulePath);
}

ScheduleFileStore::ScheduleFileStore(QString path)
    : m_path(QDir::cleanPath(std::move(path)))
{
}

bool ScheduleFileStore::exists() const
{
    return QFileInfo::exists(m_path);
}

bool ScheduleFileStore::ensureExists(const QByteArray &sample, QString *error)
{
    if (exists())
        return false;
    return write(sample, error);
}

std::optional<QByteArray> ScheduleFileStore::read(QString *error) const
{
    if (!exists())
        return std::nullopt;

    QFile file(m_path);
    if (!file.open(QIODevice::ReadOnly)) {
        if (error)
            *error = file.errorString();
        return std::nullopt;
    }
    return file.readAll();
}

bool ScheduleFileStore::write(const QByteArray &text, QString *error) const
{
    const QString directory = QFileInfo(m_path).absolutePath();
    if (!QDir().mkpath(directory)) {
        if (error)
            *error = QStringLiteral("cannot create directory: %1").arg(directory);
        return false;
    }

    QSaveFile file(m_path);
    if (!file.open(QIODevice::WriteOnly)) {
        if (error)
            *error = file.errorString();
        return false;
    }
    if (file.write(text) != text.size()) {
        if (error)
            *error = file.errorString();
        file.cancelWriting();
        return false;
    }
    if (!file.commit()) {
        if (error)
            *error = file.errorString();
        return false;
    }
    return true;
}

} // namespace hound
