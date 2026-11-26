#include "sync.h"

#include "jsonc.h"
#include "schedule.h"

#include <QCryptographicHash>
#include <QEventLoop>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QStringList>
#include <QThread>

#include <algorithm>

namespace hound {

namespace {

SyncAction classify(bool localChanged, bool remoteChanged,
                    const QString &localHash, const QString &remoteHash)
{
    if (!localChanged && !remoteChanged)
        return SyncAction::Noop;
    if (localChanged && !remoteChanged)
        return SyncAction::Upload;
    if (!localChanged && remoteChanged)
        return SyncAction::Download;
    return localHash == remoteHash ? SyncAction::Noop : SyncAction::Conflict;
}

SyncFailure failure(SyncErrorKind kind, const QString &message)
{
    return SyncFailure{kind, message};
}

SyncFailure serverFailure(int status, const QByteArray &body)
{
    if (status == 401 || status == 403)
        return failure(SyncErrorKind::Unauthorized,
                       QStringLiteral("WebDAV 认证失败，请检查用户名与密码"));
    QString message = QString::fromUtf8(body).trimmed().left(200);
    const QString detail = message.isEmpty() ? QString() : QStringLiteral(": ") + message;
    return failure(SyncErrorKind::Server,
                   QStringLiteral("WebDAV 服务器返回 HTTP %1%2").arg(status).arg(detail));
}

bool isRetryableStatus(int status)
{
    return status == 408 || status == 429 || (status >= 500 && status <= 599);
}

QString basicAuthorization(const QString &username, const QString &password)
{
    const QByteArray raw = (username + QLatin1Char(':') + password).toUtf8();
    return QStringLiteral("Basic ") + QString::fromLatin1(raw.toBase64());
}

} // namespace

SyncAction planSync(const QString &localHash,
                    const std::optional<QString> &remoteHash,
                    const std::optional<QString> &baselineHash)
{
    if (!remoteHash)
        return SyncAction::Upload;
    if (!baselineHash) {
        return localHash == *remoteHash ? SyncAction::Noop : SyncAction::Conflict;
    }
    return classify(localHash != *baselineHash,
                    *remoteHash != *baselineHash,
                    localHash,
                    *remoteHash);
}

QString syncHash(const QByteArray &text)
{
    return QString::fromLatin1(
        QCryptographicHash::hash(text, QCryptographicHash::Sha256).toHex());
}

bool SyncSettings::isConfigured() const
{
    return !server.trimmed().isEmpty()
        && !username.trimmed().isEmpty()
        && !remotePath.trimmed().isEmpty();
}

QString SyncSettings::normalizedRemotePath() const
{
    QString path = remotePath;
    while (path.startsWith(QLatin1Char('/')))
        path.remove(0, 1);
    while (path.endsWith(QLatin1Char('/')))
        path.chop(1);
    return path;
}

SyncSettingsStore::SyncSettingsStore(QString path)
    : m_file(std::move(path))
{
}

SyncSettings SyncSettingsStore::load(QString *error) const
{
    SyncSettings settings;
    QString readError;
    const auto data = m_file.read(&readError);
    if (!data) {
        if (!readError.isEmpty() && error)
            *error = readError;
        return settings;
    }

    QString stripError;
    const QString json = stripJsonc(QString::fromUtf8(*data), &stripError);
    if (json.isNull()) {
        if (error)
            *error = stripError;
        return settings;
    }

    QJsonParseError parseError;
    const QJsonDocument document = QJsonDocument::fromJson(json.toUtf8(), &parseError);
    if (document.isNull() || !document.isObject()) {
        if (error)
            *error = parseError.errorString();
        return settings;
    }

    const QJsonObject object = document.object();
    settings.server = object.value(QStringLiteral("server")).toString();
    settings.username = object.value(QStringLiteral("username")).toString();
    settings.remotePath = object.value(QStringLiteral("remotePath"))
                              .toString(QStringLiteral("/HoundClassTable/schedule.jsonc"));
    settings.autoSync = object.value(QStringLiteral("autoSync")).toBool(true);
    const QJsonValue hash = object.value(QStringLiteral("lastSyncedHash"));
    if (hash.isString() && !hash.toString().isEmpty())
        settings.lastSyncedHash = hash.toString();
    return settings;
}

bool SyncSettingsStore::save(const SyncSettings &settings, QString *error) const
{
    QJsonObject object;
    object.insert(QStringLiteral("server"), settings.server);
    object.insert(QStringLiteral("username"), settings.username);
    object.insert(QStringLiteral("remotePath"), settings.remotePath);
    object.insert(QStringLiteral("autoSync"), settings.autoSync);
    if (settings.lastSyncedHash)
        object.insert(QStringLiteral("lastSyncedHash"), *settings.lastSyncedHash);

    QByteArray text = QJsonDocument(object).toJson(QJsonDocument::Indented);
    text.append('\n');
    return m_file.write(text, error);
}

// MARK: - Qt Network 传输

SyncHttpResponse QNetworkSyncTransport::perform(const QString &method,
                                                const QUrl &url,
                                                const QByteArray &body,
                                                const QHash<QString, QString> &headers)
{
    SyncHttpResponse response;
    QNetworkAccessManager manager;
    QNetworkRequest request(url);
    request.setTransferTimeout(30'000);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::NoLessSafeRedirectPolicy);
    for (auto it = headers.cbegin(); it != headers.cend(); ++it)
        request.setRawHeader(it.key().toUtf8(), it.value().toUtf8());

    QNetworkReply *reply = nullptr;
    if (method == QLatin1String("GET")) {
        reply = manager.get(request);
    } else if (method == QLatin1String("PUT")) {
        reply = manager.put(request, body);
    } else {
        reply = manager.sendCustomRequest(request, method.toUtf8(), body);
    }

    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    loop.exec();

    response.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    response.body = reply->readAll();
    if (reply->error() != QNetworkReply::NoError && response.status == 0)
        response.error = reply->errorString();
    delete reply;
    return response;
}

// MARK: - WebDAV

WebDAVClient::WebDAVClient(QString server,
                           QString remotePath,
                           QString username,
                           QString password,
                           SyncHttpTransport *transport,
                           int maxAttempts)
    : m_server(std::move(server))
    , m_remotePath(std::move(remotePath))
    , m_username(std::move(username))
    , m_password(std::move(password))
    , m_transport(transport)
    , m_maxAttempts(std::max(1, maxAttempts))
{
}

QUrl WebDAVClient::remoteUrl(const QString &path) const
{
    const QString relative = path.isEmpty() ? m_remotePath : path;
    QString base = m_server.trimmed();
    while (base.endsWith(QLatin1Char('/')))
        base.chop(1);
    QUrl url(base);
    if (!url.isValid() || url.host().isEmpty())
        return QUrl();
    if (url.scheme() != QLatin1String("http") && url.scheme() != QLatin1String("https"))
        return QUrl();

    QString urlPath = url.path();
    if (!urlPath.endsWith(QLatin1Char('/')))
        urlPath += QLatin1Char('/');
    urlPath += relative;
    url.setPath(urlPath);
    return url;
}

bool WebDAVClient::send(const QString &method,
                        const QUrl &url,
                        const QByteArray &body,
                        QByteArray *responseBody,
                        int *status,
                        SyncFailure *failure)
{
    if (!url.isValid() || url.host().isEmpty()) {
        *failure = hound::failure(SyncErrorKind::InvalidServer,
                                  QStringLiteral("WebDAV 服务器地址非法: %1").arg(m_server));
        return false;
    }

    QHash<QString, QString> headers;
    headers.insert(QStringLiteral("Authorization"),
                   basicAuthorization(m_username, m_password));
    headers.insert(QStringLiteral("User-Agent"), QStringLiteral("HoundClassTable/0.1"));

    SyncFailure lastFailure = hound::failure(SyncErrorKind::Transport,
                                             QStringLiteral("未知错误"));
    const int delays[] = { 300, 900 };

    for (int attempt = 0; attempt < m_maxAttempts; ++attempt) {
        const SyncHttpResponse response = m_transport->perform(method, url, body, headers);
        if (!response.error.isEmpty()) {
            lastFailure = hound::failure(SyncErrorKind::Transport, response.error);
        } else if (isRetryableStatus(response.status)) {
            lastFailure = serverFailure(response.status, response.body);
        } else {
            if (responseBody)
                *responseBody = response.body;
            if (status)
                *status = response.status;
            return true;
        }

        if (attempt + 1 < m_maxAttempts)
            QThread::msleep(static_cast<unsigned long>(delays[std::min(attempt, 1)]));
    }

    *failure = lastFailure;
    return false;
}

std::optional<QByteArray> WebDAVClient::download(SyncFailure *failure, bool *ok)
{
    *ok = false;
    QByteArray body;
    int status = 0;
    if (!send(QStringLiteral("GET"), remoteUrl(), {}, &body, &status, failure))
        return std::nullopt;

    switch (status) {
    case 200:
        *ok = true;
        return body;
    case 404:
        *ok = true;
        return std::nullopt;
    case 401:
    case 403:
        *failure = hound::failure(SyncErrorKind::Unauthorized,
                                  QStringLiteral("WebDAV 认证失败，请检查用户名与密码"));
        return std::nullopt;
    default:
        *failure = serverFailure(status, body);
        return std::nullopt;
    }
}

bool WebDAVClient::upload(const QByteArray &text, SyncFailure *failure)
{
    if (!ensureParentDirectories(failure))
        return false;

    QByteArray body;
    int status = 0;
    if (!send(QStringLiteral("PUT"), remoteUrl(), text, &body, &status, failure))
        return false;
    if (status >= 200 && status <= 299)
        return true;

    *failure = serverFailure(status, body);
    return false;
}

bool WebDAVClient::ensureParentDirectories(SyncFailure *failure)
{
    QStringList components = m_remotePath.split(QLatin1Char('/'), Qt::SkipEmptyParts);
    if (components.isEmpty())
        return true;
    components.removeLast();

    QString prefix;
    for (const QString &component : components) {
        prefix = prefix.isEmpty() ? component : prefix + QLatin1Char('/') + component;
        QByteArray body;
        int status = 0;
        if (!send(QStringLiteral("MKCOL"), remoteUrl(prefix), {}, &body, &status, failure))
            return false;
        switch (status) {
        case 200:
        case 201:
        case 204:
        case 405:
            break;
        case 401:
        case 403:
            *failure = hound::failure(SyncErrorKind::Unauthorized,
                                      QStringLiteral("WebDAV 认证失败，请检查用户名与密码"));
            return false;
        default:
            *failure = serverFailure(status, body);
            return false;
        }
    }
    return true;
}

// MARK: - 同步服务

ScheduleSyncService::ScheduleSyncService(ScheduleFileStore scheduleStore,
                                         SyncSettingsStore settingsStore,
                                         QString password,
                                         std::unique_ptr<SyncHttpTransport> transport)
    : m_scheduleStore(std::move(scheduleStore))
    , m_settingsStore(std::move(settingsStore))
    , m_password(std::move(password))
    , m_transport(transport ? std::move(transport)
                            : std::make_unique<QNetworkSyncTransport>())
{
}

std::optional<SyncResult> ScheduleSyncService::sync(SyncForce force, SyncFailure *failure)
{
    QString settingsError;
    SyncSettings settings = m_settingsStore.load(&settingsError);
    if (!settingsError.isEmpty()) {
        *failure = hound::failure(SyncErrorKind::NotConfigured,
                                  QStringLiteral("同步配置格式非法: %1").arg(settingsError));
        return std::nullopt;
    }
    if (!settings.isConfigured()) {
        *failure = hound::failure(SyncErrorKind::NotConfigured,
                                  QStringLiteral("尚未配置 WebDAV 同步"));
        return std::nullopt;
    }
    if (m_password.isEmpty()) {
        *failure = hound::failure(SyncErrorKind::MissingPassword,
                                  QStringLiteral("缺少 WebDAV 密码"));
        return std::nullopt;
    }

    QString readError;
    const auto localText = m_scheduleStore.read(&readError);
    if (!localText) {
        *failure = hound::failure(SyncErrorKind::MissingLocal,
                                  readError.isEmpty()
                                      ? QStringLiteral("本地课表文件不存在")
                                      : readError);
        return std::nullopt;
    }

    WebDAVClient client(settings.server,
                        settings.normalizedRemotePath(),
                        settings.username,
                        m_password,
                        m_transport.get());
    bool downloadOK = false;
    const auto remoteText = client.download(failure, &downloadOK);
    if (!downloadOK)
        return std::nullopt;

    const QString localHash = syncHash(*localText);
    const std::optional<QString> remoteHash =
        remoteText ? std::optional<QString>(syncHash(*remoteText)) : std::nullopt;

    SyncAction action = SyncAction::Upload;
    switch (force) {
    case SyncForce::Upload:
        action = SyncAction::Upload;
        break;
    case SyncForce::Download:
        action = SyncAction::Download;
        break;
    case SyncForce::None:
        action = planSync(localHash, remoteHash, settings.lastSyncedHash);
        break;
    }

    switch (action) {
    case SyncAction::Conflict:
        *failure = hound::failure(SyncErrorKind::Conflict,
                                  QStringLiteral("本地与远端都已修改，需要选择上传或下载"));
        return std::nullopt;

    case SyncAction::Noop:
        if (settings.lastSyncedHash != localHash) {
            settings.lastSyncedHash = localHash;
            QString saveError;
            if (!m_settingsStore.save(settings, &saveError)) {
                *failure = hound::failure(SyncErrorKind::Transport, saveError);
                return std::nullopt;
            }
        }
        return SyncResult{SyncResult::Outcome::Noop, localHash};

    case SyncAction::Upload: {
        SyncFailure uploadFailure;
        if (!client.upload(*localText, &uploadFailure)) {
            *failure = uploadFailure;
            return std::nullopt;
        }
        settings.lastSyncedHash = localHash;
        QString saveError;
        if (!m_settingsStore.save(settings, &saveError)) {
            *failure = hound::failure(SyncErrorKind::Transport, saveError);
            return std::nullopt;
        }
        return SyncResult{SyncResult::Outcome::Uploaded, localHash};
    }

    case SyncAction::Download: {
        if (!remoteText || !remoteHash) {
            *failure = hound::failure(SyncErrorKind::RemoteMissing,
                                      QStringLiteral("远端课表不存在，无法下载"));
            return std::nullopt;
        }
        Schedule parsed;
        QString parseError;
        if (!parseSchedule(QString::fromUtf8(*remoteText), parsed, &parseError)) {
            *failure = hound::failure(SyncErrorKind::InvalidRemote,
                                      QStringLiteral("远端课表格式非法: %1").arg(parseError));
            return std::nullopt;
        }
        QString writeError;
        if (!m_scheduleStore.write(*remoteText, &writeError)) {
            *failure = hound::failure(SyncErrorKind::Transport, writeError);
            return std::nullopt;
        }
        settings.lastSyncedHash = *remoteHash;
        QString saveError;
        if (!m_settingsStore.save(settings, &saveError)) {
            *failure = hound::failure(SyncErrorKind::Transport, saveError);
            return std::nullopt;
        }
        return SyncResult{SyncResult::Outcome::Downloaded, *remoteHash};
    }
    }
    return std::nullopt;
}

} // namespace hound
