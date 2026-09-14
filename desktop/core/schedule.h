#pragma once

#include <QDate>
#include <QDateTime>
#include <QHash>
#include <QPair>
#include <QString>
#include <QVector>

#include <optional>

// 内核语义与 docs/format.md 一致，详见该文档。
namespace hound {

struct TimeSlot {
    QString name;
    QTime start;
    QTime end;
};

struct Subject {
    QString name;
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
};

struct Schedule {
    int formatVersion = 0;
    QString name;
    QDate semesterStart;
    QVector<TimeSlot> timeSlots;
    QHash<QString, Subject> subjects;
    // 星期 key（"mon".."sun"）-> 各节次格子 -> 周次规则数组
    QHash<QString, QVector<QVector<Rule>>> grid;
};

// 一节课的解析结果。location 为 null QString 表示无教室。
struct ClassInfo {
    int slot = 0; // 节次，从 1 开始
    QString subject;
    QString location;
};

struct CurrentAndNext {
    int week = 1;
    std::optional<ClassInfo> current;
    std::optional<ClassInfo> next;
};

// 解析 schedule.jsonc 文本。失败返回 false 并填充 error。
// 会校验 formatVersion、时间格式、weeks 表达式与 subject 引用。
bool parseSchedule(const QString &jsoncText, Schedule &out, QString *error = nullptr);

// 解析 "1-8,10" 形式的 weeks 表达式为闭区间列表。失败返回 false。
bool parseWeeks(const QString &expr, QVector<QPair<int, int>> &out);

// 周次：semesterStart 起每 7 天一周；at 早于学期开始一律按第 1 周。
int weekNumber(const QDateTime &at, const QDate &semesterStart);

// 按 format.md 语义求值：起点闭终点开、规则取第一条命中、下一课不跨天。
CurrentAndNext currentAndNext(const Schedule &schedule, const QDateTime &at);

} // namespace hound
