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
constexpr int kExpectedCaseCount = 31;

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

    // dayLayouts：命中、顺序、单双周、周次列表、回退与显式覆盖。
    // 使用内联课表，避免依赖 shared/fixtures 之外的额外文件。
    int dayLayoutPassed = 0;
    int dayLayoutFailed = 0;
    auto reportDayLayout = [&](const QString &name, const QString &failure) {
        if (failure.isEmpty()) {
            ++dayLayoutPassed;
            out() << "PASS dayLayouts (" << name << ")\n";
        } else {
            ++dayLayoutFailed;
            out() << "FAIL dayLayouts (" << name << "): " << failure << '\n';
        }
    };

    auto scheduleJson = [](const QString &dayLayouts) {
        return QStringLiteral(R"JSONC(
{
  "formatVersion": 2,
  "meta": { "name": "dayLayouts test", "semesterStart": "2025-09-01", "defaultTimeLayout": "regular" },
  "dayLayouts": %1,
  "timeLayouts": {
    "regular": {
      "name": "常规作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
      ],
    },
    "winter": {
      "name": "冬季作息",
      "entries": [
        { "id": "p1", "name": "第1节", "type": "class", "start": "09:00", "end": "09:45" },
      ],
    },
  },
  "subjects": { "chinese": { "name": "语文", "color": "#C0392B" } },
  "grid": {
    "mon": { "p1": [ { "weeks": "1-30", "subject": "chinese" } ] },
    "tue": { "p1": [ { "weeks": "1-30", "subject": "chinese" } ] },
    "wed": { "p1": [ { "weeks": "1-30", "subject": "chinese" } ] },
    "thu": { "p1": [ { "weeks": "1-30", "subject": "chinese" } ] },
  },
}
)JSONC").arg(dayLayouts);
    };

    const QString validDayLayouts = QStringLiteral(R"JSONC({
    "mon": [
      { "weeks": "1-20", "layout": "winter" },
      { "weeks": "1-20", "layout": "regular" },
    ],
    "tue": [ { "weeks": "1-20", "weekParity": "even", "layout": "winter" } ],
    "wed": [ { "weeks": "1-4,6", "layout": "winter" } ],
    "thu": [],
  })JSONC");

    hound::Schedule daySchedule;
    QString dayLayoutError;
    if (!hound::parseSchedule(scheduleJson(validDayLayouts), daySchedule, &dayLayoutError)) {
        reportDayLayout(QStringLiteral("valid fixture parses"),
                        QStringLiteral("parse failed: %1").arg(dayLayoutError));
    } else {
        reportDayLayout(QStringLiteral("valid fixture parses"), QString());

        auto checkLayout = [&](const QString &name, const QString &day, int week,
                               const QString &expected) {
            const QString actual = hound::layoutIdFor(daySchedule, day, week);
            reportDayLayout(name, actual == expected
                                      ? QString()
                                      : QStringLiteral("expected %1, got %2")
                                            .arg(expected, actual));
        };

        checkLayout(QStringLiteral("mon week 1 first rule wins"), QStringLiteral("mon"), 1,
                    QStringLiteral("winter"));
        checkLayout(QStringLiteral("mon week 20 first rule wins"), QStringLiteral("mon"), 20,
                    QStringLiteral("winter"));
        checkLayout(QStringLiteral("mon week 21 falls back to default"), QStringLiteral("mon"), 21,
                    QStringLiteral("regular"));
        checkLayout(QStringLiteral("tue odd week misses even rule"), QStringLiteral("tue"), 1,
                    QStringLiteral("regular"));
        checkLayout(QStringLiteral("tue even week hits even rule"), QStringLiteral("tue"), 2,
                    QStringLiteral("winter"));
        checkLayout(QStringLiteral("wed week 4 in range"), QStringLiteral("wed"), 4,
                    QStringLiteral("winter"));
        checkLayout(QStringLiteral("wed week 5 not in weeks list"), QStringLiteral("wed"), 5,
                    QStringLiteral("regular"));
        checkLayout(QStringLiteral("wed week 6 in weeks list"), QStringLiteral("wed"), 6,
                    QStringLiteral("winter"));
        checkLayout(QStringLiteral("thu empty rule array falls back"), QStringLiteral("thu"), 3,
                    QStringLiteral("regular"));
        checkLayout(QStringLiteral("fri unconfigured falls back"), QStringLiteral("fri"), 3,
                    QStringLiteral("regular"));

        auto checkEvaluation = [&](const QString &name, const QString &atString,
                                   const QString &layoutId, const QString &expectedCurrent,
                                   const QString &expectedNext) {
            const QDateTime at = QDateTime::fromString(atString, Qt::ISODate);
            if (!at.isValid()) {
                reportDayLayout(name, QStringLiteral("invalid at: %1").arg(atString));
                return;
            }
            const hound::CurrentAndNext result =
                hound::currentAndNext(daySchedule, at, layoutId);
            const QString actualCurrent = result.current ? result.current->slot : QString();
            const QString actualNext = result.next ? result.next->slot : QString();
            QString failure;
            if (actualCurrent != expectedCurrent) {
                failure = QStringLiteral("current expected %1, got %2")
                              .arg(expectedCurrent.isEmpty() ? QStringLiteral("null")
                                                             : expectedCurrent,
                                   actualCurrent.isEmpty() ? QStringLiteral("null")
                                                           : actualCurrent);
            } else if (actualNext != expectedNext) {
                failure = QStringLiteral("next expected %1, got %2")
                              .arg(expectedNext.isEmpty() ? QStringLiteral("null") : expectedNext,
                                   actualNext.isEmpty() ? QStringLiteral("null") : actualNext);
            }
            reportDayLayout(name, failure);
        };

        // 2025-09-01 周一 / 09-02 周二 / 09-04 周四 / 09-09 周二（第 2 周）/
        // 2026-01-19 周一（第 21 周）。
        checkEvaluation(QStringLiteral("eval mon week 1 uses first rule winter"),
                        QStringLiteral("2025-09-01T08:30:00+08:00"), QString(),
                        QString(), QStringLiteral("p1"));
        checkEvaluation(QStringLiteral("explicit layout beats dayLayouts"),
                        QStringLiteral("2025-09-01T08:30:00+08:00"), QStringLiteral("regular"),
                        QStringLiteral("p1"), QString());
        checkEvaluation(QStringLiteral("eval mon week 21 falls back to regular"),
                        QStringLiteral("2026-01-19T08:30:00+08:00"), QString(),
                        QStringLiteral("p1"), QString());
        checkEvaluation(QStringLiteral("eval tue odd week falls back to regular"),
                        QStringLiteral("2025-09-02T08:30:00+08:00"), QString(),
                        QStringLiteral("p1"), QString());
        checkEvaluation(QStringLiteral("eval tue week 2 uses winter"),
                        QStringLiteral("2025-09-09T08:30:00+08:00"), QString(),
                        QString(), QStringLiteral("p1"));
        checkEvaluation(QStringLiteral("eval thu unconfigured uses regular"),
                        QStringLiteral("2025-09-04T08:30:00+08:00"), QString(),
                        QStringLiteral("p1"), QString());
    }

    auto checkRejected = [&](const QString &name, const QString &dayLayouts) {
        hound::Schedule ignored;
        QString error;
        if (hound::parseSchedule(scheduleJson(dayLayouts), ignored, &error))
            reportDayLayout(name, QStringLiteral("parse succeeded, expected rejection"));
        else if (error.isEmpty())
            reportDayLayout(name, QStringLiteral("parse failed without error message"));
        else
            reportDayLayout(name, QString());
    };

    checkRejected(QStringLiteral("unknown layout is rejected even if never matched"),
                  QStringLiteral(R"({ "mon": [ { "weeks": "31-40", "layout": "summer" } ] })"));
    checkRejected(QStringLiteral("full day name is rejected"),
                  QStringLiteral(R"({ "monday": [ { "weeks": "1-20", "layout": "winter" } ] })"));
    checkRejected(QStringLiteral("invalid weekParity is rejected"),
                  QStringLiteral(R"({ "mon": [ { "weeks": "1-20",
                                     "weekParity": "weekly", "layout": "winter" } ] })"));
    checkRejected(QStringLiteral("invalid weeks is rejected"),
                  QStringLiteral(R"({ "mon": [ { "weeks": "0-3", "layout": "winter" } ] })"));
    checkRejected(QStringLiteral("missing layout is rejected"),
                  QStringLiteral(R"({ "mon": [ { "weeks": "1-20" } ] })"));
    checkRejected(QStringLiteral("dayLayouts non-object is rejected"),
                  QStringLiteral(R"([ { "weeks": "1-20", "layout": "winter" } ])"));
    checkRejected(QStringLiteral("day value non-array is rejected"),
                  QStringLiteral(R"({ "mon": { "weeks": "1-20", "layout": "winter" } })"));

    out() << (failed == 0 && negativeFailed == 0 && dayLayoutFailed == 0 ? "OK: " : "FAILED: ")
          << passed << '/' << cases.size() << " cases passed, " << negativePassed
          << "/1 negative passed, " << dayLayoutPassed << '/'
          << (dayLayoutPassed + dayLayoutFailed) << " dayLayouts checks passed\n";
    return failed == 0 && negativeFailed == 0 && dayLayoutFailed == 0 ? 0 : 1;
}
