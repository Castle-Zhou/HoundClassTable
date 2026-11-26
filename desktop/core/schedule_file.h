#pragma once

#include <QByteArray>
#include <QString>

#include <optional>

namespace hound {

/// 平台默认课表路径：
/// - Windows: %APPDATA%/HoundClassTable/schedule.jsonc
/// - macOS: ~/Library/Application Support/HoundClassTable/schedule.jsonc
/// - Linux: $XDG_CONFIG_HOME/houndclasstable/schedule.jsonc（缺省 ~/.config）
QString defaultSchedulePath();

/// 显式参数 > HOUNDCLASSTABLE_FILE > 平台默认路径。
QString resolveSchedulePath(const QString &explicitPath = {});

/// 同步配置默认路径：课表文件同目录的 sync.jsonc。
QString defaultSyncSettingsPath(const QString &schedulePath);

/// 显式参数 > HOUNDCLASSTABLE_SYNC_FILE > 课表同目录。
QString resolveSyncSettingsPath(const QString &schedulePath,
                                const QString &explicitPath = {});

/// 课表文件读写：UTF-8 原样文本、父目录自动创建、QSaveFile 原子替换。
class ScheduleFileStore {
public:
    explicit ScheduleFileStore(QString path);

    const QString &path() const { return m_path; }
    bool exists() const;

    /// 文件不存在时写入示例内容；返回是否发生了创建。
    bool ensureExists(const QByteArray &sample, QString *error = nullptr);

    /// 读取原始文本；文件不存在时返回 nullopt；读取失败设置 error。
    std::optional<QByteArray> read(QString *error = nullptr) const;

    /// 原子写入；父目录不存在时自动创建。
    bool write(const QByteArray &text, QString *error = nullptr) const;

private:
    QString m_path;
};

} // namespace hound
