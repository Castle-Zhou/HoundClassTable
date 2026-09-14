// 跑 shared/fixtures/expected.json 中的全部 case，逐字段比对。
// 流程与 shared/fixtures/README.md「各端如何消费」一致。
#include "schedule.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <QTextStream>

namespace {

QTextStream &out()
{
    static QTextStream ts(stdout);
    return ts;
}

QString classInfoToString(const std::optional<hound::ClassInfo> &info)
{
    if (!info)
        return QStringLiteral("null");
    return QStringLiteral("{ slot: %1, subject: %2, location: %3 }")
        .arg(info->slot)
        .arg(info->subject)
        .arg(info->location.isNull() ? QStringLiteral("null")
                                     : QStringLiteral("\"%1\"").arg(info->location));
}

// 比对 actual 与期望的 JSON 值（null 或 { slot, subject, location }）。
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
    if (!actual) {
        detail = QStringLiteral("expected object, got null");
        return false;
    }
    const QJsonObject obj = expected.toObject();
    if (actual->slot != obj.value(QStringLiteral("slot")).toInt()) {
        detail = QStringLiteral("slot mismatch: expected %1, got %2")
                     .arg(obj.value(QStringLiteral("slot")).toInt())
                     .arg(actual->slot);
        return false;
    }
    if (actual->subject != obj.value(QStringLiteral("subject")).toString()) {
        detail = QStringLiteral("subject mismatch: expected %1, got %2")
                     .arg(obj.value(QStringLiteral("subject")).toString(), actual->subject);
        return false;
    }
    const QJsonValue loc = obj.value(QStringLiteral("location"));
    if (loc.isNull() != actual->location.isNull()
        || (!loc.isNull() && loc.toString() != actual->location)) {
        detail = QStringLiteral("location mismatch: expected %1, got %2")
                     .arg(loc.isNull() ? QStringLiteral("null")
                                       : QStringLiteral("\"%1\"").arg(loc.toString()))
                     .arg(actual->location.isNull()
                              ? QStringLiteral("null")
                              : QStringLiteral("\"%1\"").arg(actual->location));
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

    int passed = 0;
    int failed = 0;

    for (int i = 0; i < cases.size(); ++i) {
        const QJsonObject testCase = cases.at(i).toObject();
        const QString fileName = testCase.value(QStringLiteral("file")).toString();
        const QString atString = testCase.value(QStringLiteral("at")).toString();
        const QString comment = testCase.value(QStringLiteral("comment")).toString();
        const QJsonObject expect = testCase.value(QStringLiteral("expect")).toObject();

        const QString label = QStringLiteral("case %1 (%2 %3)")
                                  .arg(i + 1)
                                  .arg(fileName, atString);

        QString failure;
        do {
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

            const hound::CurrentAndNext result = hound::currentAndNext(schedule, at);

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

    out() << (failed == 0 ? "OK: " : "FAILED: ") << passed << '/' << cases.size()
          << " cases passed\n";
    return failed == 0 ? 0 : 1;
}
