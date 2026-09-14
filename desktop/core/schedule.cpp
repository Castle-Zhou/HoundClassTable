#include "schedule.h"

#include "jsonc.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

namespace hound {

namespace {

const char *kDayKeys[] = { "mon", "tue", "wed", "thu", "fri", "sat", "sun" };

QString dayKey(const QDate &date)
{
    const int dow = date.dayOfWeek(); // 1 = 周一 .. 7 = 周日
    return QString::fromLatin1(kDayKeys[dow - 1]);
}

bool fail(QString *error, const QString &message)
{
    if (error)
        *error = message;
    return false;
}

bool parseTime(const QJsonValue &value, QTime &out, QString *error)
{
    const QTime t = QTime::fromString(value.toString(), QStringLiteral("HH:mm"));
    if (!t.isValid())
        return fail(error, QStringLiteral("invalid time: %1").arg(value.toString()));
    out = t;
    return true;
}

bool parseRule(const QJsonObject &obj, Rule &out, QString *error)
{
    if (!parseWeeks(obj.value(QStringLiteral("weeks")).toString(), out.weekRanges))
        return fail(error, QStringLiteral("invalid weeks expression: %1")
                             .arg(obj.value(QStringLiteral("weeks")).toString()));

    const QString parity = obj.value(QStringLiteral("weekParity")).toString();
    if (parity == QLatin1String("odd"))
        out.parity = WeekParity::Odd;
    else if (parity == QLatin1String("even"))
        out.parity = WeekParity::Even;
    else if (!parity.isEmpty())
        return fail(error, QStringLiteral("invalid weekParity: %1").arg(parity));

    out.subjectId = obj.value(QStringLiteral("subject")).toString();
    if (out.subjectId.isEmpty())
        return fail(error, QStringLiteral("rule missing subject"));

    if (obj.contains(QStringLiteral("location")))
        out.location = obj.value(QStringLiteral("location")).toString();
    return true;
}

bool matchesRule(const Rule &rule, int week)
{
    if (rule.parity == WeekParity::Odd && week % 2 == 0)
        return false;
    if (rule.parity == WeekParity::Even && week % 2 != 0)
        return false;
    for (const auto &range : rule.weekRanges) {
        if (week >= range.first && week <= range.second)
            return true;
    }
    return false;
}

// 解析某格子在给定周次下的命中规则（取第一条命中），无命中返回 nullopt。
std::optional<ClassInfo> resolveCell(const Schedule &schedule, const QVector<Rule> &cell,
                                     int week, int slotNumber)
{
    for (const Rule &rule : cell) {
        if (!matchesRule(rule, week))
            continue;
        ClassInfo info;
        info.slot = slotNumber;
        info.subject = rule.subjectId;
        if (!rule.location.isNull()) {
            info.location = rule.location; // 规则 location 优先
        } else {
            const auto it = schedule.subjects.constFind(rule.subjectId);
            if (it != schedule.subjects.constEnd())
                info.location = it->location; // 其次科目默认教室（可能也是 null）
        }
        return info;
    }
    return std::nullopt;
}

} // namespace

bool parseWeeks(const QString &expr, QVector<QPair<int, int>> &out)
{
    out.clear();
    const QStringList parts = expr.split(u',', Qt::SkipEmptyParts);
    if (parts.isEmpty())
        return false;
    for (const QString &raw : parts) {
        const QString part = raw.trimmed();
        const qsizetype dash = part.indexOf(u'-');
        if (dash < 0) {
            bool ok = false;
            const int n = part.toInt(&ok);
            if (!ok || n <= 0)
                return false;
            out.append({ n, n });
        } else {
            bool okA = false, okB = false;
            const int a = part.left(dash).trimmed().toInt(&okA);
            const int b = part.mid(dash + 1).trimmed().toInt(&okB);
            if (!okA || !okB || a <= 0 || a > b)
                return false;
            out.append({ a, b });
        }
    }
    return true;
}

bool parseSchedule(const QString &jsoncText, Schedule &out, QString *error)
{
    QString stripError;
    const QString json = stripJsonc(jsoncText, &stripError);
    if (!stripError.isEmpty())
        return fail(error, stripError);

    QJsonParseError parseError{};
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !doc.isObject())
        return fail(error, QStringLiteral("invalid JSON: %1").arg(parseError.errorString()));

    const QJsonObject root = doc.object();

    const int version = root.value(QStringLiteral("formatVersion")).toInt(-1);
    if (version != 1)
        return fail(error, QStringLiteral("unsupported formatVersion: %1").arg(version));
    out.formatVersion = version;

    const QJsonObject meta = root.value(QStringLiteral("meta")).toObject();
    out.name = meta.value(QStringLiteral("name")).toString();
    out.semesterStart = QDate::fromString(meta.value(QStringLiteral("semesterStart")).toString(),
                                          QStringLiteral("yyyy-MM-dd"));
    if (!out.semesterStart.isValid())
        return fail(error, QStringLiteral("invalid meta.semesterStart"));

    out.timeSlots.clear();
    const QJsonArray slotArray = root.value(QStringLiteral("timeSlots")).toArray();
    for (const QJsonValue &v : slotArray) {
        const QJsonObject obj = v.toObject();
        TimeSlot slot;
        slot.name = obj.value(QStringLiteral("name")).toString();
        if (!parseTime(obj.value(QStringLiteral("start")), slot.start, error)
            || !parseTime(obj.value(QStringLiteral("end")), slot.end, error))
            return false;
        if (slot.start >= slot.end)
            return fail(error, QStringLiteral("timeSlot start must be before end"));
        out.timeSlots.append(slot);
    }

    out.subjects.clear();
    const QJsonObject subjects = root.value(QStringLiteral("subjects")).toObject();
    for (auto it = subjects.begin(); it != subjects.end(); ++it) {
        const QJsonObject obj = it.value().toObject();
        Subject subject;
        subject.name = obj.value(QStringLiteral("name")).toString();
        subject.color = obj.value(QStringLiteral("color")).toString();
        subject.teacher = obj.value(QStringLiteral("teacher")).toString();
        if (obj.contains(QStringLiteral("location")))
            subject.location = obj.value(QStringLiteral("location")).toString();
        out.subjects.insert(it.key(), subject);
    }

    out.grid.clear();
    const QJsonObject grid = root.value(QStringLiteral("grid")).toObject();
    for (auto dayIt = grid.begin(); dayIt != grid.end(); ++dayIt) {
        QVector<QVector<Rule>> cells;
        const QJsonArray cellArray = dayIt.value().toArray();
        cells.reserve(cellArray.size());
        for (const QJsonValue &cellValue : cellArray) {
            QVector<Rule> rules;
            const QJsonArray ruleArray = cellValue.toArray();
            rules.reserve(ruleArray.size());
            for (const QJsonValue &ruleValue : ruleArray) {
                Rule rule;
                if (!parseRule(ruleValue.toObject(), rule, error))
                    return false;
                if (!out.subjects.contains(rule.subjectId))
                    return fail(error, QStringLiteral("unknown subject: %1").arg(rule.subjectId));
                rules.append(rule);
            }
            cells.append(rules);
        }
        out.grid.insert(dayIt.key(), cells);
    }

    return true;
}

int weekNumber(const QDateTime &at, const QDate &semesterStart)
{
    const qint64 days = semesterStart.daysTo(at.date());
    if (days < 0)
        return 1;
    return static_cast<int>(days / 7) + 1;
}

CurrentAndNext currentAndNext(const Schedule &schedule, const QDateTime &at)
{
    CurrentAndNext result;
    result.week = weekNumber(at, schedule.semesterStart);

    const QVector<QVector<Rule>> cells = schedule.grid.value(dayKey(at.date()));
    const QTime t = at.time();

    const int slotCount = schedule.timeSlots.size();
    int currentSlotIndex = -1;
    for (int i = 0; i < slotCount; ++i) {
        const TimeSlot &slot = schedule.timeSlots[i];
        if (slot.start <= t && t < slot.end) { // 起点闭、终点开
            currentSlotIndex = i;
            break;
        }
    }

    auto cellAt = [&cells](int i) -> const QVector<Rule> * {
        return i < cells.size() ? &cells[i] : nullptr;
    };

    if (currentSlotIndex >= 0) {
        if (const QVector<Rule> *cell = cellAt(currentSlotIndex))
            result.current = resolveCell(schedule, *cell, result.week, currentSlotIndex + 1);
    }

    // 下一课：仅看今天 start 晚于当前时刻的节次，不跨天。
    for (int i = 0; i < slotCount; ++i) {
        if (schedule.timeSlots[i].start <= t)
            continue;
        const QVector<Rule> *cell = cellAt(i);
        if (!cell)
            continue;
        if (auto info = resolveCell(schedule, *cell, result.week, i + 1)) {
            result.next = info;
            break;
        }
    }

    return result;
}

} // namespace hound
