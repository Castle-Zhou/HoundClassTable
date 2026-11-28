#include "schedule.h"

#include "jsonc.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>

namespace hound {

namespace {

const char *kDayKeys[] = { "mon", "tue", "wed", "thu", "fri", "sat", "sun" };

bool isDayKey(const QString &key)
{
    for (const char *day : kDayKeys) {
        if (key == QLatin1String(day))
            return true;
    }
    return false;
}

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

    if (obj.contains(QStringLiteral("span"))) {
        const QJsonValue spanValue = obj.value(QStringLiteral("span"));
        const int span = spanValue.toInt(-1); // 非整数 / 超出 int 范围时返回 -1
        if (!spanValue.isDouble() || span < 1)
            return fail(error, QStringLiteral("rule span must be an integer >= 1"));
        out.span = span;
    }
    return true;
}

bool parseDayLayoutRule(const QJsonObject &obj, DayLayoutRule &out, QString *error)
{
    const QJsonValue weeksValue = obj.value(QStringLiteral("weeks"));
    QVector<QPair<int, int>> ranges;
    if (!weeksValue.isString() || !parseWeeks(weeksValue.toString(), ranges))
        return fail(error, QStringLiteral("invalid dayLayouts weeks expression: %1")
                             .arg(weeksValue.toString()));
    out.weeks = weeksValue.toString();

    if (obj.contains(QStringLiteral("weekParity"))) {
        const QJsonValue parityValue = obj.value(QStringLiteral("weekParity"));
        const QString parity = parityValue.toString();
        if (!parityValue.isString()
            || (parity != QLatin1String("odd") && parity != QLatin1String("even")))
            return fail(error, QStringLiteral("invalid dayLayouts weekParity: %1").arg(parity));
        out.weekParity = parity;
    }

    const QJsonValue layoutValue = obj.value(QStringLiteral("layout"));
    if (!layoutValue.isString() || layoutValue.toString().isEmpty())
        return fail(error, QStringLiteral("dayLayouts rule missing layout"));
    out.layout = layoutValue.toString();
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

        // interruptsSpan 只对 break 有意义；class 上的同名字段被忽略。
        if (entry.type == QLatin1String("break")
            && entryObj.contains(QStringLiteral("interruptsSpan"))) {
            const QJsonValue interruptsValue = entryObj.value(QStringLiteral("interruptsSpan"));
            if (!interruptsValue.isBool())
                return fail(error, QStringLiteral(
                    "interruptsSpan must be a boolean for break %1 in layout %2")
                    .arg(entry.id, id));
            entry.interruptsSpan = interruptsValue.toBool();
        }

        out.entries.append(entry);
    }
    return true;
}

bool inWeekRanges(const QVector<QPair<int, int>> &weekRanges, int week)
{
    for (const auto &range : weekRanges) {
        if (week >= range.first && week <= range.second)
            return true;
    }
    return false;
}

bool matchesRule(const Rule &rule, int week)
{
    if (rule.parity == WeekParity::Odd && week % 2 == 0)
        return false;
    if (rule.parity == WeekParity::Even && week % 2 != 0)
        return false;
    return inWeekRanges(rule.weekRanges, week);
}

bool matchesDayLayoutRule(const DayLayoutRule &rule, int week)
{
    if (rule.weekParity == QLatin1String("odd") && week % 2 == 0)
        return false;
    if (rule.weekParity == QLatin1String("even") && week % 2 != 0)
        return false;
    QVector<QPair<int, int>> weekRanges;
    if (!parseWeeks(rule.weeks, weekRanges)) // 解析阶段已校验；此处仅防御
        return false;
    return inWeekRanges(weekRanges, week);
}

// 由命中规则为一节课生成结果；blockStart 是连堂起点（非连堂时等于 slot）。
ClassInfo makeClassInfo(const Schedule &schedule, const TimeEntry &entry, const Rule &rule,
                        const QString &blockStart)
{
    ClassInfo info;
    info.slot = entry.id;
    info.slotName = entry.name;
    info.blockStart = blockStart;
    info.span = rule.span;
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

// 覆盖解析：先从 X 之前的锚点由近到远找命中且覆盖 X 的 span 规则，
// 否则退回 X 自己的规则（第一条命中）。classEntries 只含 class 时间点。
std::optional<ClassInfo> resolveClass(const Schedule &schedule,
                                      const QVector<const TimeEntry *> &classEntries,
                                      const QHash<QString, QVector<Rule>> &dayGrid,
                                      int targetOrdinal, int week)
{
    const TimeEntry &target = *classEntries.at(targetOrdinal);

    for (int anchorOrdinal = targetOrdinal - 1; anchorOrdinal >= 0; --anchorOrdinal) {
        const TimeEntry &anchor = *classEntries.at(anchorOrdinal);
        const auto it = dayGrid.constFind(anchor.id);
        if (it == dayGrid.constEnd())
            continue;
        for (const Rule &rule : *it) {
            if (rule.span < 2 || !matchesRule(rule, week))
                continue;
            if (targetOrdinal - anchorOrdinal >= rule.span)
                continue; // 该规则不覆盖 X
            return makeClassInfo(schedule, target, rule, anchor.id);
        }
    }

    const auto it = dayGrid.constFind(target.id);
    if (it != dayGrid.constEnd()) {
        for (const Rule &rule : *it) {
            if (!matchesRule(rule, week))
                continue;
            return makeClassInfo(schedule, target, rule, target.id);
        }
    }
    return std::nullopt;
}

// 校验每条 span > 1 的规则在每一套时间表中都成立。
bool validateSpanRules(const Schedule &schedule, QString *error)
{
    for (auto dayIt = schedule.grid.constBegin(); dayIt != schedule.grid.constEnd(); ++dayIt) {
        const QHash<QString, QVector<Rule>> &cells = dayIt.value();
        for (auto cellIt = cells.constBegin(); cellIt != cells.constEnd(); ++cellIt) {
            for (const Rule &rule : cellIt.value()) {
                if (rule.span <= 1)
                    continue;
                for (auto layoutIt = schedule.timeLayouts.constBegin();
                     layoutIt != schedule.timeLayouts.constEnd(); ++layoutIt) {
                    const QString &layoutId = layoutIt.key();
                    const QVector<TimeEntry> &entries = layoutIt.value().entries;

                    int anchorIndex = -1;
                    for (int i = 0; i < entries.size(); ++i) {
                        if (entries.at(i).id == cellIt.key()) {
                            anchorIndex = i;
                            break;
                        }
                    }
                    if (anchorIndex < 0)
                        return fail(error, QStringLiteral(
                            "span rule anchor %1 (day %2, span %3) is missing in layout %4")
                            .arg(cellIt.key(), dayIt.key(), QString::number(rule.span), layoutId));
                    if (entries.at(anchorIndex).type != QLatin1String("class"))
                        return fail(error, QStringLiteral(
                            "span rule anchor %1 (day %2) is not a class entry in layout %3")
                            .arg(cellIt.key(), dayIt.key(), layoutId));

                    int classCount = 0;
                    int lastClassIndex = -1;
                    for (int i = anchorIndex; i < entries.size(); ++i) {
                        if (entries.at(i).type != QLatin1String("class"))
                            continue;
                        if (++classCount == rule.span) {
                            lastClassIndex = i;
                            break;
                        }
                    }
                    if (lastClassIndex < 0)
                        return fail(error, QStringLiteral(
                            "span rule anchor %1 (day %2, span %3) exceeds the class entries of layout %4")
                            .arg(cellIt.key(), dayIt.key(), QString::number(rule.span), layoutId));

                    for (int i = anchorIndex + 1; i < lastClassIndex; ++i) {
                        const TimeEntry &between = entries.at(i);
                        if (between.type == QLatin1String("break") && between.interruptsSpan) {
                            return fail(error, QStringLiteral(
                                "span rule anchor %1 (day %2, span %3) crosses interrupting break %4 in layout %5")
                                .arg(cellIt.key(), dayIt.key(), QString::number(rule.span),
                                     between.id, layoutId));
                        }
                    }
                }
            }
        }
    }
    return true;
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

    out.dayLayouts.clear();
    if (root.contains(QStringLiteral("dayLayouts"))) {
        const QJsonValue dayLayoutsValue = root.value(QStringLiteral("dayLayouts"));
        if (!dayLayoutsValue.isObject())
            return fail(error, QStringLiteral("dayLayouts must be an object"));
        const QJsonObject dayLayoutsObj = dayLayoutsValue.toObject();
        for (auto dayIt = dayLayoutsObj.begin(); dayIt != dayLayoutsObj.end(); ++dayIt) {
            if (!isDayKey(dayIt.key()))
                return fail(error, QStringLiteral("invalid dayLayouts day key: %1")
                                     .arg(dayIt.key()));
            if (!dayIt.value().isArray())
                return fail(error, QStringLiteral("dayLayouts.%1 must be an array")
                                     .arg(dayIt.key()));

            QVector<DayLayoutRule> rules;
            const QJsonArray ruleArray = dayIt.value().toArray();
            rules.reserve(ruleArray.size());
            for (const QJsonValue &ruleValue : ruleArray) {
                if (!ruleValue.isObject())
                    return fail(error, QStringLiteral(
                        "dayLayouts.%1 rules must be objects").arg(dayIt.key()));
                DayLayoutRule rule;
                if (!parseDayLayoutRule(ruleValue.toObject(), rule, error))
                    return false;
                if (!out.timeLayouts.contains(rule.layout))
                    return fail(error, QStringLiteral(
                        "dayLayouts.%1 references unknown layout: %2")
                        .arg(dayIt.key(), rule.layout));
                rules.append(rule);
            }
            out.dayLayouts.insert(dayIt.key(), rules);
        }
    }

    out.subjects.clear();
    const QJsonObject subjects = root.value(QStringLiteral("subjects")).toObject();
    for (auto it = subjects.begin(); it != subjects.end(); ++it) {
        const QJsonObject obj = it.value().toObject();
        Subject subject;
        subject.name = obj.value(QStringLiteral("name")).toString();
        if (obj.contains(QStringLiteral("shortName")))
            subject.shortName = obj.value(QStringLiteral("shortName")).toString();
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

    if (!validateSpanRules(out, error))
        return false;

    return true;
}

int weekNumber(const QDateTime &at, const QDate &semesterStart)
{
    // 第 1 周是包含 semesterStart 的那一周，周一是该周起点。
    const QDate weekOneMonday = semesterStart.addDays(-(semesterStart.dayOfWeek() - 1));
    const qint64 days = weekOneMonday.daysTo(at.date());
    return qMax(1, static_cast<int>(days / 7) + 1);
}

QString layoutIdFor(const Schedule &schedule, const QString &dayKey, int week)
{
    const auto it = schedule.dayLayouts.constFind(dayKey);
    if (it != schedule.dayLayouts.constEnd()) {
        for (const DayLayoutRule &rule : *it) {
            if (matchesDayLayoutRule(rule, week))
                return rule.layout;
        }
    }
    return schedule.defaultTimeLayout;
}

CurrentAndNext currentAndNext(const Schedule &schedule, const QDateTime &at,
                              const QString &layoutId)
{
    CurrentAndNext result;
    result.week = weekNumber(at, schedule.semesterStart);

    const QString todayKey = dayKey(at.date());
    const QString activeLayoutId =
        layoutId.isEmpty() ? layoutIdFor(schedule, todayKey, result.week) : layoutId;
    const auto layoutIt = schedule.timeLayouts.constFind(activeLayoutId);
    if (layoutIt == schedule.timeLayouts.constEnd())
        return result;

    const QVector<TimeEntry> &entries = layoutIt.value().entries;
    const QHash<QString, QVector<Rule>> dayGrid = schedule.grid.value(todayKey);
    const QTime t = at.time();

    // class 时间点的序号（跳过 break），覆盖范围按该序号计算。
    QVector<const TimeEntry *> classEntries;
    QHash<QString, int> classOrdinals;
    for (const TimeEntry &entry : entries) {
        if (entry.type != QLatin1String("class"))
            continue;
        classOrdinals.insert(entry.id, classEntries.size());
        classEntries.append(&entry);
    }

    auto resolveAt = [&](int ordinal) {
        return resolveClass(schedule, classEntries, dayGrid, ordinal, result.week);
    };

    // 当前时段：按 entries 顺序取第一个 start <= t < end 的项。
    int currentEntryIndex = -1;
    for (int i = 0; i < entries.size(); ++i) {
        if (entries.at(i).start <= t && t < entries.at(i).end) {
            currentEntryIndex = i;
            break;
        }
    }

    if (currentEntryIndex >= 0) {
        const TimeEntry &entry = entries.at(currentEntryIndex);
        if (entry.type == QLatin1String("break")) {
            BreakInfo info;
            info.id = entry.id;
            info.name = entry.name;
            info.start = entry.start;
            info.end = entry.end;
            result.currentBreak = info;
        } else {
            const auto ordinalIt = classOrdinals.constFind(entry.id);
            if (ordinalIt != classOrdinals.constEnd())
                result.current = resolveAt(*ordinalIt);
        }
    }

    // 下一课：current 非空时从整个连堂块之后开始，否则从 t 所在 entry 之后开始；
    // 只扫今天的 class entry，不跨天。
    int nextFromOrdinal = -1;
    if (result.current) {
        const auto blockIt = classOrdinals.constFind(result.current->blockStart);
        if (blockIt != classOrdinals.constEnd())
            nextFromOrdinal = *blockIt + result.current->span;
        else
            nextFromOrdinal = classOrdinals.value(result.current->slot, -1) + 1;
    } else {
        int scanIndex = entries.size();
        if (currentEntryIndex >= 0) {
            scanIndex = currentEntryIndex + 1;
        } else {
            for (int i = 0; i < entries.size(); ++i) {
                if (entries.at(i).start > t) {
                    scanIndex = i;
                    break;
                }
            }
        }
        for (int i = scanIndex; i < entries.size(); ++i) {
            if (entries.at(i).type != QLatin1String("class"))
                continue;
            nextFromOrdinal = classOrdinals.value(entries.at(i).id, -1);
            break;
        }
    }

    for (int ordinal = nextFromOrdinal;
         ordinal >= 0 && ordinal < classEntries.size(); ++ordinal) {
        if (auto info = resolveAt(ordinal)) {
            result.next = info;
            break;
        }
    }

    return result;
}

} // namespace hound
