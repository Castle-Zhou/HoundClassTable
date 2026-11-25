#include "schedule.h"

#include "jsonc.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>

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

bool parseLayout(const QString &id, const QJsonObject &obj, TimeLayout &out, QString *error)
{
    out.name = obj.value(QStringLiteral("name")).toString();

    QSet<QString> seenIds;
    QTime previousStart;
    const QJsonArray entries = obj.value(QStringLiteral("entries")).toArray();
    out.entries.reserve(entries.size());
    for (const QJsonValue &value : entries) {
        const QJsonObject entryObj = value.toObject();
        TimeEntry entry;
        entry.id = entryObj.value(QStringLiteral("id")).toString();
        if (entry.id.isEmpty())
            return fail(error, QStringLiteral("time entry missing id in layout %1").arg(id));
        if (seenIds.contains(entry.id))
            return fail(error, QStringLiteral("duplicate time entry id %1 in layout %2")
                                 .arg(entry.id, id));
        seenIds.insert(entry.id);

        entry.name = entryObj.value(QStringLiteral("name")).toString();
        entry.type = entryObj.value(QStringLiteral("type")).toString();
        if (entry.type != QLatin1String("class") && entry.type != QLatin1String("break"))
            return fail(error, QStringLiteral("invalid entry type %1 in layout %2")
                                 .arg(entry.type, id));

        if (!parseTime(entryObj.value(QStringLiteral("start")), entry.start, error)
            || !parseTime(entryObj.value(QStringLiteral("end")), entry.end, error))
            return false;
        if (entry.start >= entry.end)
            return fail(error, QStringLiteral("time entry %1 start must be before end in layout %2")
                                 .arg(entry.id, id));
        if (previousStart.isValid() && entry.start < previousStart)
            return fail(error, QStringLiteral("time entries must be sorted by start in layout %1")
                                 .arg(id));
        previousStart = entry.start;

        out.entries.append(entry);
    }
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
std::optional<ClassInfo> resolveCell(const Schedule &schedule, const TimeEntry &entry,
                                     const QVector<Rule> &cell, int week)
{
    for (const Rule &rule : cell) {
        if (!matchesRule(rule, week))
            continue;
        ClassInfo info;
        info.slot = entry.id;
        info.slotName = entry.name;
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

    out = Schedule{};

    const int version = root.value(QStringLiteral("formatVersion")).toInt(-1);
    if (version != 2)
        return fail(error, QStringLiteral("unsupported formatVersion: %1").arg(version));
    out.formatVersion = version;

    const QJsonObject meta = root.value(QStringLiteral("meta")).toObject();
    out.name = meta.value(QStringLiteral("name")).toString();
    out.semesterStart = QDate::fromString(meta.value(QStringLiteral("semesterStart")).toString(),
                                          QStringLiteral("yyyy-MM-dd"));
    if (!out.semesterStart.isValid())
        return fail(error, QStringLiteral("invalid meta.semesterStart"));
    out.defaultTimeLayout = meta.value(QStringLiteral("defaultTimeLayout")).toString();

    out.timeLayouts.clear();
    const QJsonObject layouts = root.value(QStringLiteral("timeLayouts")).toObject();
    for (auto it = layouts.begin(); it != layouts.end(); ++it) {
        TimeLayout layout;
        if (!parseLayout(it.key(), it.value().toObject(), layout, error))
            return false;
        out.timeLayouts.insert(it.key(), layout);
    }
    if (!out.timeLayouts.contains(out.defaultTimeLayout))
        return fail(error, QStringLiteral("meta.defaultTimeLayout not found: %1")
                             .arg(out.defaultTimeLayout));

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
        QHash<QString, QVector<Rule>> cells;
        const QJsonObject dayObj = dayIt.value().toObject();
        for (auto cellIt = dayObj.begin(); cellIt != dayObj.end(); ++cellIt) {
            QVector<Rule> rules;
            const QJsonArray ruleArray = cellIt.value().toArray();
            rules.reserve(ruleArray.size());
            for (const QJsonValue &ruleValue : ruleArray) {
                Rule rule;
                if (!parseRule(ruleValue.toObject(), rule, error))
                    return false;
                if (!out.subjects.contains(rule.subjectId))
                    return fail(error, QStringLiteral("unknown subject: %1").arg(rule.subjectId));
                rules.append(rule);
            }
            cells.insert(cellIt.key(), rules);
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

CurrentAndNext currentAndNext(const Schedule &schedule, const QDateTime &at,
                              const QString &layoutId)
{
    CurrentAndNext result;
    result.week = weekNumber(at, schedule.semesterStart);

    const QString activeLayoutId = layoutId.isEmpty() ? schedule.defaultTimeLayout : layoutId;
    const auto layoutIt = schedule.timeLayouts.constFind(activeLayoutId);
    if (layoutIt == schedule.timeLayouts.constEnd())
        return result;

    const TimeLayout &layout = *layoutIt;
    const QHash<QString, QVector<Rule>> dayGrid = schedule.grid.value(dayKey(at.date()));
    const QTime t = at.time();

    auto cellFor = [&dayGrid](const QString &entryId) -> const QVector<Rule> * {
        const auto it = dayGrid.constFind(entryId);
        return it == dayGrid.constEnd() ? nullptr : &*it;
    };

    // 当前时段：按 entries 顺序取第一个 start <= t < end 的项。
    for (const TimeEntry &entry : layout.entries) {
        if (!(entry.start <= t && t < entry.end))
            continue;
        if (entry.type == QLatin1String("break")) {
            BreakInfo info;
            info.id = entry.id;
            info.name = entry.name;
            info.start = entry.start;
            info.end = entry.end;
            result.currentBreak = info;
        } else if (const QVector<Rule> *cell = cellFor(entry.id)) {
            result.current = resolveCell(schedule, entry, *cell, result.week);
        }
        break;
    }

    // 下一课：仅看今天 start 晚于当前时刻的 class entry，不跨天。
    for (const TimeEntry &entry : layout.entries) {
        if (entry.type != QLatin1String("class") || entry.start <= t)
            continue;
        const QVector<Rule> *cell = cellFor(entry.id);
        if (!cell)
            continue;
        if (auto info = resolveCell(schedule, entry, *cell, result.week)) {
            result.next = info;
            break;
        }
    }

    return result;
}

} // namespace hound
