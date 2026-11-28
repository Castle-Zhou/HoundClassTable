// semesterStart 不必是周一：第 1 周取它所在周的周一。
#include "schedule.h"

#include <QDate>
#include <QDateTime>
#include <QTextStream>
#include <QTime>

namespace {

int failures = 0;

void check(bool condition, const QString &name)
{
    if (!condition) {
        ++failures;
        QTextStream(stdout) << "FAIL: " << name << '\n';
    }
}

int week(const QDate &date, const QDate &start)
{
    return hound::weekNumber(QDateTime(date, QTime(8, 0)), start);
}

} // namespace

int main()
{
    const QDate mondayStart = QDate(2025, 9, 1);
    check(week(QDate(2025, 9, 1), mondayStart) == 1, QStringLiteral("monday start week 1"));
    check(week(QDate(2025, 9, 7), mondayStart) == 1, QStringLiteral("sunday stays week 1"));
    check(week(QDate(2025, 9, 8), mondayStart) == 2, QStringLiteral("next monday week 2"));
    check(week(QDate(2025, 10, 27), mondayStart) == 9, QStringLiteral("monday start week 9"));

    const QDate tuesdayStart = QDate(2026, 9, 1); // 周二；第 1 周周一是 2026-08-31
    check(week(QDate(2026, 8, 31), tuesdayStart) == 1, QStringLiteral("tuesday start aligns to monday"));
    check(week(QDate(2026, 9, 1), tuesdayStart) == 1, QStringLiteral("semester start is week 1"));
    check(week(QDate(2026, 9, 6), tuesdayStart) == 1, QStringLiteral("sunday stays week 1"));
    check(week(QDate(2026, 9, 7), tuesdayStart) == 2, QStringLiteral("next monday week 2"));
    check(week(QDate(2026, 11, 28), tuesdayStart) == 13, QStringLiteral("nov 28 is week 13"));
    check(week(QDate(2026, 11, 30), tuesdayStart) == 14, QStringLiteral("nov 30 is week 14"));
    check(week(QDate(2026, 8, 30), tuesdayStart) == 1, QStringLiteral("before week 1 clamps"));

    QTextStream(stdout) << (failures == 0 ? "OK" : "FAILED")
                        << ": week number tests, " << failures << " failure(s)\n";
    return failures == 0 ? 0 : 1;
}
