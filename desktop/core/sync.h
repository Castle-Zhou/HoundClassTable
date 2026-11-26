#pragma once

#include "schedule_file.h"

#include <QByteArray>
#include <QHash>
#include <QString>
#include <QUrl>

#include <memory>
#include <optional>

namespace hound {

// 同步契约见 docs/runtime.md，三端算法一致。

enum class SyncAction { Noop, Upload, Download, Conflict };

SyncAction planSync(const QString &localHash,
                    const std::optional<QString> &remoteHash,
                    const std::optional<QString> &baselineHash);

/// 课表文本的 SHA-256 十六进制小写表示。
QString syncHash(const QByteArray &text);

struct SyncSettings {
    QString server;
    QString username;
    QString remotePath = QStringLiteral("/HoundClassTable/schedule.jsonc");
    bool autoSync = true;
    std::optional<QString> lastSyncedHash;

    bool isConfigured() const;
    QString normalizedRemotePath() const;

    bool operator==(const SyncSettings &other) const
    {
        return server == other.server
            && username == other.username
            && remotePath == other.remotePath
            && autoSync == other.autoSync
            && lastSyncedHash == other.lastSyncedHash;
    }
};

/// 课表同目录的 sync.jsonc；密码不写入该文件。
class SyncSettingsStore {
public:
    explicit SyncSettingsStore(QString path);

    const QString &path() const { return m_file.path(); }
    SyncSettings load(QString *error = nullptr) const;
    bool save(const SyncSettings &settings, QString *error = nullptr) const;

private:
    ScheduleFileStore m_file;
};

enum class SyncForce { None, Upload, Download };

enum class SyncErrorKind {
    NotConfigured,
    MissingPassword,
    MissingLocal,
    InvalidServer,
    Unauthorized,
    Conflict,
    RemoteMissing,
    InvalidRemote,
    Server,
    Transport,
};

struct SyncFailure {
    SyncErrorKind kind = SyncErrorKind::Transport;
    QString message;
};

struct SyncResult {
    enum class Outcome { Noop, Uploaded, Downloaded };
    Outcome outcome;
    QString hash;
};

/// 可替换的 HTTP 层，测试里用它模拟 WebDAV 服务器。
struct SyncHttpResponse {
    int status = 0;
    QByteArray body;
    QString error;
};

class SyncHttpTransport {
public:
    virtual ~SyncHttpTransport() = default;
    virtual SyncHttpResponse perform(const QString &method,
                                     const QUrl &url,
                                     const QByteArray &body,
                                     const QHash<QString, QString> &headers) = 0;
};

/// Qt Network 实现；每个请求用局部 QEventLoop 等待完成，供 CLI/GUI 同步调用。
class QNetworkSyncTransport : public SyncHttpTransport {
public:
    SyncHttpResponse perform(const QString &method,
                             const QUrl &url,
                             const QByteArray &body,
                             const QHash<QString, QString> &headers) override;
};

/// 只操作单个远端文件的 WebDAV 客户端。
class WebDAVClient {
public:
    WebDAVClient(QString server,
                 QString remotePath,
                 QString username,
                 QString password,
                 SyncHttpTransport *transport,
                 int maxAttempts = 3);

    /// 远端存在时返回内容，404 返回 nullopt；`ok` 区分“远端不存在”与失败。
    std::optional<QByteArray> download(SyncFailure *failure, bool *ok);
    bool upload(const QByteArray &text, SyncFailure *failure);

private:
    bool ensureParentDirectories(SyncFailure *failure);
    bool send(const QString &method,
              const QUrl &url,
              const QByteArray &body,
              QByteArray *responseBody,
              int *status,
              SyncFailure *failure);
    QUrl remoteUrl(const QString &path = {}) const;

    QString m_server;
    QString m_remotePath;
    QString m_username;
    QString m_password;
    SyncHttpTransport *m_transport;
    int m_maxAttempts;
};

/// 以整个 schedule.jsonc 为单位的同步服务；冲突时不写任何一边。
class ScheduleSyncService {
public:
    ScheduleSyncService(ScheduleFileStore scheduleStore,
                        SyncSettingsStore settingsStore,
                        QString password,
                        std::unique_ptr<SyncHttpTransport> transport = nullptr);

    std::optional<SyncResult> sync(SyncForce force, SyncFailure *failure);

private:
    ScheduleFileStore m_scheduleStore;
    SyncSettingsStore m_settingsStore;
    QString m_password;
    std::unique_ptr<SyncHttpTransport> m_transport;
};

} // namespace hound
