// 桌面端文件层与 WebDAV 同步核心测试。
#include "schedule.h"
#include "schedule_file.h"
#include "sync.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QTextStream>

#include <memory>
#include <optional>

namespace {

int failures = 0;

QTextStream &out()
{
    static QTextStream stream(stdout);
    return stream;
}

void check(bool condition, const QString &name)
{
    if (!condition) {
        ++failures;
        out() << "FAIL: " << name << '\n';
    }
}

QByteArray scheduleText(const QString &name)
{
    return QStringLiteral(R"({
      "formatVersion": 2,
      "meta": { "name": "%1", "semesterStart": "2026-09-01",
                "defaultTimeLayout": "regular" },
      "timeLayouts": {
        "regular": {
          "name": "常规作息",
          "entries": [
            { "id": "p1", "name": "第1节", "type": "class",
              "start": "08:00", "end": "08:45" }
          ]
        }
      },
      "subjects": { "math": { "name": "数学", "color": "#2980B9" } },
      "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "math" } ] } }
    })")
        .arg(name)
        .toUtf8();
}

class FakeTransport : public hound::SyncHttpTransport {
public:
    std::optional<QByteArray> remote;
    QStringList log;
    QString authorization;
    int failuresRemaining = 0;

    hound::SyncHttpResponse perform(const QString &method,
                                    const QUrl &url,
                                    const QByteArray &body,
                                    const QHash<QString, QString> &headers) override
    {
        log.append(method + QStringLiteral(" ") + url.path());
        authorization = headers.value(QStringLiteral("Authorization"));

        if (failuresRemaining > 0 && method == QLatin1String("PUT")) {
            --failuresRemaining;
            return {500, QByteArrayLiteral("failed"), {}};
        }
        if (method == QLatin1String("GET")) {
            if (remote)
                return {200, *remote, {}};
            return {404, {}, {}};
        }
        if (method == QLatin1String("PUT")) {
            remote = body;
            return {201, {}, {}};
        }
        if (method == QLatin1String("MKCOL"))
            return {405, {}, {}};
        return {405, {}, {}};
    }
};

struct Context {
    std::unique_ptr<QTemporaryDir> directory;
    std::unique_ptr<hound::ScheduleFileStore> scheduleStore;
    std::unique_ptr<hound::SyncSettingsStore> settingsStore;
    std::unique_ptr<hound::ScheduleSyncService> service;
    FakeTransport *server = nullptr;
    QByteArray local;
};

Context makeContext(const QByteArray &local,
                    std::optional<QByteArray> remote,
                    std::optional<QString> baseline,
                    const QString &password = QStringLiteral("secret"))
{
    Context context;
    context.local = local;
    context.directory = std::make_unique<QTemporaryDir>();
    const QString root = context.directory->path();
    const QString schedulePath = QDir(root).filePath(QStringLiteral("schedule.jsonc"));
    context.scheduleStore =
        std::make_unique<hound::ScheduleFileStore>(schedulePath);
    context.scheduleStore->write(local);

    hound::SyncSettings settings;
    settings.server = QStringLiteral("https://example.com/dav");
    settings.username = QStringLiteral("user");
    settings.remotePath = QStringLiteral("/HoundClassTable/schedule.jsonc");
    settings.autoSync = false;
    settings.lastSyncedHash = baseline;

    context.settingsStore = std::make_unique<hound::SyncSettingsStore>(
        QDir(root).filePath(QStringLiteral("sync.jsonc")));
    context.settingsStore->save(settings);

    auto fake = std::make_unique<FakeTransport>();
    fake->remote = std::move(remote);
    context.server = fake.get();
    context.service = std::make_unique<hound::ScheduleSyncService>(
        *context.scheduleStore, *context.settingsStore, password, std::move(fake));
    return context;
}

void testPlanner()
{
    using hound::SyncAction;
    check(hound::planSync("a", std::nullopt, std::nullopt) == SyncAction::Upload,
          QStringLiteral("remote missing uploads"));
    check(hound::planSync("a", std::nullopt, QStringLiteral("a")) == SyncAction::Upload,
          QStringLiteral("remote missing with baseline uploads"));
    check(hound::planSync("a", QStringLiteral("a"), std::nullopt) == SyncAction::Noop,
          QStringLiteral("first sync equal is noop"));
    check(hound::planSync("a", QStringLiteral("b"), std::nullopt) == SyncAction::Conflict,
          QStringLiteral("first sync different conflicts"));
    check(hound::planSync("a", QStringLiteral("a"), QStringLiteral("a")) == SyncAction::Noop,
          QStringLiteral("in sync is noop"));
    check(hound::planSync("b", QStringLiteral("a"), QStringLiteral("a")) == SyncAction::Upload,
          QStringLiteral("local changed uploads"));
    check(hound::planSync("a", QStringLiteral("b"), QStringLiteral("a")) == SyncAction::Download,
          QStringLiteral("remote changed downloads"));
    check(hound::planSync("b", QStringLiteral("c"), QStringLiteral("a")) == SyncAction::Conflict,
          QStringLiteral("both changed conflicts"));
    check(hound::planSync("b", QStringLiteral("b"), QStringLiteral("a")) == SyncAction::Noop,
          QStringLiteral("both changed to same is noop"));
}

void testHash()
{
    check(hound::syncHash("hello")
              == QStringLiteral("2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"),
          QStringLiteral("SHA-256 matches"));
}

void testPaths()
{
    const QByteArray previous = qgetenv("HOUNDCLASSTABLE_FILE");
    qputenv("HOUNDCLASSTABLE_FILE", QByteArray("/tmp/hound/env/schedule.jsonc"));
    check(hound::resolveSchedulePath() == QStringLiteral("/tmp/hound/env/schedule.jsonc"),
          QStringLiteral("schedule path reads environment"));
    check(hound::resolveSchedulePath(QStringLiteral("/tmp/explicit.jsonc"))
              == QStringLiteral("/tmp/explicit.jsonc"),
          QStringLiteral("explicit path wins"));

    const QString settings = hound::defaultSyncSettingsPath(
        QStringLiteral("/tmp/hound/schedule.jsonc"));
    check(settings == QStringLiteral("/tmp/hound/sync.jsonc"),
          QStringLiteral("settings path is next to schedule"));
    check(hound::resolveSyncSettingsPath(QStringLiteral("/tmp/hound/schedule.jsonc"),
                                         QStringLiteral("/tmp/other.jsonc"))
              == QStringLiteral("/tmp/other.jsonc"),
          QStringLiteral("explicit settings path wins"));

    if (previous.isEmpty())
        qunsetenv("HOUNDCLASSTABLE_FILE");
    else
        qputenv("HOUNDCLASSTABLE_FILE", previous);
}

void testFileStore()
{
    QTemporaryDir directory;
    const QString path = QDir(directory.path())
                             .filePath(QStringLiteral("nested/schedule.jsonc"));
    hound::ScheduleFileStore store(path);
    QString error;

    check(store.ensureExists(scheduleText(QStringLiteral("示例")), &error),
          QStringLiteral("first ensure creates file"));
    check(!store.ensureExists(QByteArrayLiteral("other"), &error),
          QStringLiteral("second ensure is a no-op"));

    const auto text = store.read(&error);
    check(text.has_value(), QStringLiteral("file can be read"));
    hound::Schedule parsed;
    check(text && hound::parseSchedule(QString::fromUtf8(*text), parsed, &error),
          QStringLiteral("stored schedule parses"));
    check(parsed.name == QStringLiteral("示例"), QStringLiteral("schedule name round trips"));

    check(store.write(QByteArrayLiteral("new"), &error),
          QStringLiteral("overwrite succeeds"));
    check(store.read() == std::optional<QByteArray>(QByteArrayLiteral("new")),
          QStringLiteral("overwrite replaced content"));

    hound::ScheduleFileStore missing(QDir(directory.path())
                                         .filePath(QStringLiteral("missing.jsonc")));
    check(!missing.read().has_value(), QStringLiteral("missing file returns nullopt"));
}

void testSettingsStore()
{
    QTemporaryDir directory;
    const QString path = QDir(directory.path()).filePath(QStringLiteral("sync.jsonc"));
    hound::SyncSettingsStore store(path);
    QString error;

    const hound::SyncSettings defaults = store.load(&error);
    check(error.isEmpty() && defaults.remotePath.endsWith(QStringLiteral("schedule.jsonc")),
          QStringLiteral("missing settings returns defaults"));

    QFile file(path);
    check(file.open(QIODevice::WriteOnly), QStringLiteral("write raw settings"));
    file.write(R"({
      // 服务器
      "server": "https://example.com/dav",
      "username": "user",
      "remotePath": "/HoundClassTable/schedule.jsonc",
      "autoSync": false,
      "lastSyncedHash": "abc",
    })");
    file.close();

    hound::SyncSettings loaded = store.load(&error);
    check(error.isEmpty(), QStringLiteral("settings with comments parse"));
    check(loaded.server == QStringLiteral("https://example.com/dav"),
          QStringLiteral("settings server round trips"));
    check(!loaded.autoSync, QStringLiteral("settings autoSync round trips"));
    check(loaded.lastSyncedHash == std::optional<QString>(QStringLiteral("abc")),
          QStringLiteral("settings baseline round trips"));

    check(store.save(loaded, &error), QStringLiteral("settings save succeeds"));
    check(store.load(&error) == loaded, QStringLiteral("saved settings reload"));
}

void testService()
{
    using hound::SyncErrorKind;
    using hound::SyncForce;
    using hound::SyncResult;

    const QByteArray a = scheduleText(QStringLiteral("课表 A"));
    const QByteArray b = scheduleText(QStringLiteral("课表 B"));

    {
        auto context = makeContext(a, std::nullopt, std::nullopt);
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::None, &failure);
        check(result && result->outcome == SyncResult::Outcome::Uploaded,
              QStringLiteral("service uploads when remote missing"));
        check(context.server->remote == std::optional<QByteArray>(a),
              QStringLiteral("upload stores local text"));
        check(context.settingsStore->load().lastSyncedHash
                  == std::optional<QString>(hound::syncHash(a)),
              QStringLiteral("upload updates baseline"));
    }

    {
        auto context = makeContext(a, b, hound::syncHash(a));
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::None, &failure);
        check(result && result->outcome == SyncResult::Outcome::Downloaded,
              QStringLiteral("service downloads remote change"));
        check(context.scheduleStore->read() == std::optional<QByteArray>(b),
              QStringLiteral("download writes remote text"));
    }

    {
        auto context = makeContext(a, b, QStringLiteral("old"));
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::None, &failure);
        check(!result && failure.kind == SyncErrorKind::Conflict,
              QStringLiteral("service reports conflict"));
        check(context.scheduleStore->read() == std::optional<QByteArray>(a),
              QStringLiteral("conflict keeps local"));
        check(context.server->remote == std::optional<QByteArray>(b),
              QStringLiteral("conflict keeps remote"));
    }

    {
        auto context = makeContext(a, b, QStringLiteral("old"));
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::Upload, &failure);
        check(result && context.server->remote == std::optional<QByteArray>(a),
              QStringLiteral("forced upload overrides conflict"));
    }

    {
        auto context = makeContext(a, b, QStringLiteral("old"));
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::Download, &failure);
        check(result && context.scheduleStore->read() == std::optional<QByteArray>(b),
              QStringLiteral("forced download overrides conflict"));
    }

    {
        auto context = makeContext(a, QByteArrayLiteral("{ invalid }"), hound::syncHash(a));
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::Download, &failure);
        check(!result && failure.kind == SyncErrorKind::InvalidRemote,
              QStringLiteral("invalid remote is rejected"));
        check(context.scheduleStore->read() == std::optional<QByteArray>(a),
              QStringLiteral("invalid remote keeps local"));
    }

    {
        auto context = makeContext(a, std::nullopt, std::nullopt, QString());
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::None, &failure);
        check(!result && failure.kind == SyncErrorKind::MissingPassword,
              QStringLiteral("missing password is rejected"));
        check(context.server->log.isEmpty(),
              QStringLiteral("missing password sends no request"));
    }

    {
        auto context = makeContext(a, std::nullopt, std::nullopt);
        context.server->failuresRemaining = 2;
        hound::SyncFailure failure;
        const auto result = context.service->sync(SyncForce::None, &failure);
        check(result && result->outcome == SyncResult::Outcome::Uploaded,
              QStringLiteral("retry recovers from two server errors"));
        check(context.server->log.count(QStringLiteral("PUT /dav/HoundClassTable/schedule.jsonc"))
                  == 3,
              QStringLiteral("PUT retried three times"));
        check(context.server->authorization
                  == QStringLiteral("Basic dXNlcjpzZWNyZXQ="),
              QStringLiteral("Basic auth header is set"));
    }
}

} // namespace

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);

    testPlanner();
    testHash();
    testPaths();
    testFileStore();
    testSettingsStore();
    testService();

    out() << (failures == 0 ? "OK" : "FAILED") << ": desktop sync tests, "
          << failures << " failure(s)\n";
    return failures == 0 ? 0 : 1;
}
