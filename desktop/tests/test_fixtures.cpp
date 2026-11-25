// 跑 shared/fixtures/expected.json 中的全部 case，逐字段比对。
// 流程与 shared/fixtures/README.md「各端如何消费」一致。
#include "schedule.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <QTextStream>

#include <initializer_list>

namespace {

// expected.json 的 case 数量，防止语料被删漏时测试静默通过。
constexpr int kExpectedCaseCount = 29;

QTextStream &out()
{
    static QTextStream ts(stdout);
    return ts;
}

QString quotedOrNull(const QString &value)
{
    return value.isNull() ? QStringLiteral("null") : QStringLiteral("\"%1\"").arg(value);
}

QString classInfoToString(const std::optional<hound::ClassInfo> &info)
{
    if (!info)
        return QStringLiteral("null");
    return QStringLiteral("{ slot: \"%1\", slotName: \"%2\", blockStart: \"%3\", span: %4, "
                          "subject: %5, location: %6 }")
        .arg(info->slot, info->slotName, info->blockStart)
        .arg(info->span)
        .arg(info->subject, quotedOrNull(info->location));
}

QString breakInfoToString(const std::optional<hound::BreakInfo> &info)
{
    if (!info)
        return QStringLiteral("null");
    return QStringLiteral("{ id: \"%1\", name: \"%2\", start: \"%3\", end: \"%4\" }")
        .arg(info->id, info->name, info->start.toString(QStringLiteral("HH:mm")),
             info->end.toString(QStringLiteral("HH:mm")));
}

bool hasFields(const QJsonObject &obj, std::initializer_list<const char *> keys, QString &detail)
{
    for (const char *key : keys) {
        if (!obj.contains(QLatin1String(key))) {
            detail = QStringLiteral("expected object missing field: %1").arg(QLatin1String(key));
            return false;
        }
    }
    return true;
}

// 比对 actual 与期望的 JSON 值（null 或 { slot, slotName, blockStart, span, subject, location }）。
bool checkClassInfo(const std::optional<hound::ClassInfo> &actual, const QJsonValue &expected,
                    QString &detail)
{
    if (expected.isNull()) {
        if (actual) {
            detail = QStringLiteral("expected null, got %1").arg(classInfoToString(actual));
            return false;
        }
        return true;
    }
    if (!expected.isObject()) {
        detail = QStringLiteral("expected value is neither null nor object");
        return false;
    }
    if (!actual) {
        detail = QStringLiteral("expected object, got null");
        return false;
    }
    const QJsonObject obj = expected.toObject();
    if (!hasFields(obj, { "slot", "slotName", "blockStart", "span", "subject", "location" },
                   detail))
        return false;

    const QString slot = obj.value(QStringLiteral("slot")).toString();
    if (actual->slot != slot) {
        detail = QStringLiteral("slot mismatch: expected \"%1\", got \"%2\"")
                     .arg(slot, actual->slot);
        return false;
    }
    const QString slotName = obj.value(QStringLiteral("slotName")).toString();
    if (actual->slotName != slotName) {
        detail = QStringLiteral("slotName mismatch: expected \"%1\", got \"%2\"")
                     .arg(slotName, actual->slotName);
        return false;
    }
    const QString blockStart = obj.value(QStringLiteral("blockStart")).toString();
    if (actual->blockStart != blockStart) {
        detail = QStringLiteral("blockStart mismatch: expected \"%1\", got \"%2\"")
                     .arg(blockStart, actual->blockStart);
        return false;
    }
    const int span = obj.value(QStringLiteral("span")).toInt();
    if (actual->span != span) {
        detail = QStringLiteral("span mismatch: expected %1, got %2")
                     .arg(span)
                     .arg(actual->span);
        return false;
    }
    const QString subject = obj.value(QStringLiteral("subject")).toString();
    if (actual->subject != subject) {
        detail = QStringLiteral("subject mismatch: expected \"%1\", got \"%2\"")
                     .arg(subject, actual->subject);
        return false;
    }
    const QJsonValue loc = obj.value(QStringLiteral("location"));
    if (loc.isNull() != actual->location.isNull()
        || (!loc.isNull() && loc.toString() != actual->location)) {
        detail = QStringLiteral("location mismatch: expected %1, got %2")
                     .arg(loc.isNull() ? QStringLiteral("null")
                                       : QStringLiteral("\"%1\"").arg(loc.toString()),
                          quotedOrNull(actual->location));
        return false;
    }
    return true;
}

// 比对 currentBreak（null 或 { id, name, start, end }，时间为 "HH:mm"）。
bool checkBreakInfo(const std::optional<hound::BreakInfo> &actual, const QJsonValue &expected,
                    QString &detail)
{
    if (expected.isNull()) {
        if (actual) {
            detail = QStringLiteral("expected null, got %1").arg(breakInfoToString(actual));
            return false;
        }
        return true;
    }
    if (!expected.isObject()) {
        detail = QStringLiteral("expected value is neither null nor object");
        return false;
    }
    if (!actual) {
        detail = QStringLiteral("expected object, got null");
        return false;
    }
    const QJsonObject obj = expected.toObject();
    if (!hasFields(obj, { "id", "name", "start", "end" }, detail))
        return false;

    const QString id = obj.value(QStringLiteral("id")).toString();
    if (actual->id != id) {
        detail = QStringLiteral("id mismatch: expected \"%1\", got \"%2\"").arg(id, actual->id);
        return false;
    }
    const QString name = obj.value(QStringLiteral("name")).toString();
    if (actual->name != name) {
        detail = QStringLiteral("name mismatch: expected \"%1\", got \"%2\"")
                     .arg(name, actual->name);
        return false;
    }
    const QString start = obj.value(QStringLiteral("start")).toString();
    if (actual->start.toString(QStringLiteral("HH:mm")) != start) {
        detail = QStringLiteral("start mismatch: expected \"%1\", got \"%2\"")
                     .arg(start, actual->start.toString(QStringLiteral("HH:mm")));
        return false;
    }
    const QString end = obj.value(QStringLiteral("end")).toString();
    if (actual->end.toString(QStringLiteral("HH:mm")) != end) {
        detail = QStringLiteral("end mismatch: expected \"%1\", got \"%2\"")
                     .arg(end, actual->end.toString(QStringLiteral("HH:mm")));
        return false;
    }
    return true;
}

} // namespace

int main()
{
    const QString fixturesDir = QStringLiteral(FIXTURES_DIR);

    QFile expectedFile(fixturesDir + QStringLiteral("/expected.json"));
    if (!expectedFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        out() << "FATAL: cannot open expected.json: " << expectedFile.errorString() << '\n';
        return 1;
    }
    const QJsonDocument expectedDoc = QJsonDocument::fromJson(expectedFile.readAll());
    const QJsonArray cases = expectedDoc.object().value(QStringLiteral("cases")).toArray();
    if (cases.size() != kExpectedCaseCount) {
        out() << "FATAL: expected " << kExpectedCaseCount << " cases, got " << cases.size()
              << '\n';
        return 1;
    }

    int passed = 0;
    int failed = 0;

    for (int i = 0; i < cases.size(); ++i) {
        const QJsonObject testCase = cases.at(i).toObject();
        const QString fileName = testCase.value(QStringLiteral("file")).toString();
        const QString atString = testCase.value(QStringLiteral("at")).toString();
        const QString layoutId = testCase.value(QStringLiteral("layout")).toString();
        const QString comment = testCase.value(QStringLiteral("comment")).toString();
        const QJsonObject expect = testCase.value(QStringLiteral("expect")).toObject();

        QString label = QStringLiteral("case %1 (%2 %3").arg(i + 1).arg(fileName, atString);
        if (!layoutId.isEmpty())
            label += QStringLiteral(" layout=%1").arg(layoutId);
        label += QStringLiteral(")");

        QString failure;
        do {
            if (!expect.contains(QStringLiteral("current"))
                || !expect.contains(QStringLiteral("currentBreak"))
                || !expect.contains(QStringLiteral("next"))) {
                failure = QStringLiteral("expect must contain current, currentBreak and next");
                break;
            }

            QFile scheduleFile(fixturesDir + QLatin1Char('/') + fileName);
            if (!scheduleFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
                failure = QStringLiteral("cannot open fixture: %1").arg(scheduleFile.errorString());
                break;
            }
            hound::Schedule schedule;
            QString error;
            if (!hound::parseSchedule(QString::fromUtf8(scheduleFile.readAll()), schedule, &error)) {
                failure = QStringLiteral("parse failed: %1").arg(error);
                break;
            }
            const QDateTime at = QDateTime::fromString(atString, Qt::ISODate);
            if (!at.isValid()) {
                failure = QStringLiteral("invalid at: %1").arg(atString);
                break;
            }

            const hound::CurrentAndNext result =
                hound::currentAndNext(schedule, at, layoutId);

            const int expectedWeek = expect.value(QStringLiteral("week")).toInt();
            if (result.week != expectedWeek) {
                failure = QStringLiteral("week mismatch: expected %1, got %2")
                              .arg(expectedWeek)
                              .arg(result.week);
                break;
            }
            if (!checkClassInfo(result.current, expect.value(QStringLiteral("current")), failure)) {
                failure = QStringLiteral("current: ") + failure;
                break;
            }
            if (!checkBreakInfo(result.currentBreak, expect.value(QStringLiteral("currentBreak")),
                                failure)) {
                failure = QStringLiteral("currentBreak: ") + failure;
                break;
            }
            if (!checkClassInfo(result.next, expect.value(QStringLiteral("next")), failure)) {
                failure = QStringLiteral("next: ") + failure;
                break;
            }
        } while (false);

        if (failure.isEmpty()) {
            ++passed;
            out() << "PASS " << label << " — " << comment << '\n';
        } else {
            ++failed;
            out() << "FAIL " << label << " — " << comment << "\n     " << failure << '\n';
        }
    }

    // 负向语料：span 跨过打断型 break，解析必须失败且给出错误信息。
    int negativePassed = 0;
    int negativeFailed = 0;
    {
        const QString invalidName = QStringLiteral("invalid-span-across-break.schedule.jsonc");
        QFile invalidFile(fixturesDir + QLatin1Char('/') + invalidName);
        QString failure;
        if (!invalidFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
            failure = QStringLiteral("cannot open fixture: %1").arg(invalidFile.errorString());
        } else {
            hound::Schedule schedule;
            QString error;
            if (hound::parseSchedule(QString::fromUtf8(invalidFile.readAll()), schedule, &error))
                failure = QStringLiteral("parse succeeded, expected rejection");
            else if (error.isEmpty())
                failure = QStringLiteral("parse failed without error message");
        }
        if (failure.isEmpty()) {
            ++negativePassed;
            out() << "PASS negative (" << invalidName << ")\n";
        } else {
            ++negativeFailed;
            out() << "FAIL negative (" << invalidName << "): " << failure << '\n';
        }
    }

    out() << (failed == 0 && negativeFailed == 0 ? "OK: " : "FAILED: ") << passed << '/'
          << cases.size() << " cases passed, " << negativePassed << "/1 negative passed\n";
    return failed == 0 && negativeFailed == 0 ? 0 : 1;
}
