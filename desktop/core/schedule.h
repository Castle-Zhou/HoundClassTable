#pragma once

#include <QDate>
#include <QDateTime>
#include <QHash>
#include <QPair>
#include <QString>
#include <QTime>
#include <QVector>

#include <optional>

// 内核语义与 docs/format.md 一致，详见该文档。
namespace hound {

// 时间表中的一个时间点。type 为 "class" 或 "break"。
struct TimeEntry {
    QString id;   // 稳定 id，也是 grid 的 key
    QString name; // 显示名
    QString type;
    QTime start;
    QTime end;
    bool interruptsSpan = true; // 仅 break 有意义；false 时连堂可以跨过
};

struct TimeLayout {
    QString name;
    QVector<TimeEntry> entries; // 按 start 升序
};

struct Subject {
    QString name;
    QString shortName; // null = 未设置，UI 自行缩写
    QString color;
    QString teacher;
    QString location; // null = 无默认教室
};

enum class WeekParity { Any, Odd, Even };

struct Rule {
    QVector<QPair<int, int>> weekRanges; // 闭区间；"10" 存为 (10, 10)
    WeekParity parity = WeekParity::Any;
    QString subjectId;
    QString location; // null = 未覆盖
    int span = 1;     // 从锚点起连续覆盖的 class 时间点数
};

// dayLayouts 中的一条规则：按 weeks / weekParity 命中时使用 layout。
struct DayLayoutRule {
    QString weeks;      // 必填，"1-8,10" 形式
    QString weekParity; // null/空 = 不限制；否则 "odd" / "even"
    QString layout;     // timeLayouts 的 key
};

struct Schedule {
    int formatVersion = 0;
    QString name;
    QDate semesterStart; // 第 1 周内的一天，不必是周一
    QString defaultTimeLayout;
    QHash<QString, TimeLayout> timeLayouts;
    // 星期 key（"mon".."sun"）-> 按顺序匹配的按日时间表规则；未配置的星期不存在
    QHash<QString, QVector<DayLayoutRule>> dayLayouts;
    QHash<QString, Subject> subjects;
    // 星期 key（"mon".."sun"）-> 时间点 id -> 周次规则数组
    QHash<QString, QHash<QString, QVector<Rule>>> grid;
};

// 一节课的解析结果。location 为 null QString 表示无教室。
struct ClassInfo {
    QString slot;       // 当前物理时间点 id（不是连堂起点）
    QString slotName;   // 当前时间表中该 entry 的显示名
    QString blockStart; // 连堂起点 id；非连堂时等于 slot
    int span = 1;       // 该规则覆盖的连续 class 时间点数
    QString subject;
    QString location;
};

struct BreakInfo {
    QString id;
    QString name;
    QTime start;
    QTime end;
};

struct CurrentAndNext {
    int week = 1;
    std::optional<ClassInfo> current;
    std::optional<BreakInfo> currentBreak;
    std::optional<ClassInfo> next;
};

// 解析 schedule.jsonc 文本。失败返回 false 并填充 error。
// 会校验 formatVersion（必须为 2）、时间格式、layout/entry 结构、
// weeks 表达式、subject 引用、dayLayouts 的星期/周次/parity/layout 引用，
// 以及 span 规则在每一套时间表中的合法性。
bool parseSchedule(const QString &jsoncText, Schedule &out, QString *error = nullptr);

// 解析 "1-8,10" 形式的 weeks 表达式为闭区间列表。失败返回 false。
bool parseWeeks(const QString &expr, QVector<QPair<int, int>> &out);

// 周次：第 1 周是包含 semesterStart 的那一周（周一起算）；
// at 早于第 1 周周一的一律按第 1 周。
int weekNumber(const QDateTime &at, const QDate &semesterStart);

// 当天使用的时间表 id：按 dayLayouts[dayKey] 数组顺序取第一条命中 week 的规则，
// 未配置或全部未命中时返回 schedule.defaultTimeLayout。
QString layoutIdFor(const Schedule &schedule, const QString &dayKey, int week);

// 按 format.md 语义求值：起点闭终点开、规则取第一条命中、连堂覆盖解析、
// 下一课跳过当前连堂块且不跨天。
// layoutId 非空时显式使用该时间表；为空时按当天星期与周次查 dayLayouts，
// 未命中回退 schedule.defaultTimeLayout。不存在的时间表返回空结果。
CurrentAndNext currentAndNext(const Schedule &schedule, const QDateTime &at,
                              const QString &layoutId = QString());

} // namespace hound
