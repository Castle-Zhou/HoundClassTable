package com.houndclasstable.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/**
 * schedule.jsonc 内核。格式与语义契约见 docs/format.md，
 * 行为一致性由 shared/fixtures/ 测试语料保证。
 */

@Serializable
data class Schedule(
    val formatVersion: Int,
    val meta: Meta,
    val timeLayouts: Map<String, TimeLayout>,
    val subjects: Map<String, Subject>,
    val grid: Map<String, Map<String, List<Rule>>>,
) {
    init {
        require(formatVersion == FORMAT_VERSION) {
            "不支持的 formatVersion: $formatVersion（当前仅支持 $FORMAT_VERSION）"
        }
        require(meta.defaultTimeLayout in timeLayouts) {
            "meta.defaultTimeLayout 引用了不存在的时间表: ${meta.defaultTimeLayout}"
        }
    }

    /** meta.semesterStart 解析为日期，第 1 周第 1 天。 */
    val semesterStart: LocalDate get() = LocalDate.parse(meta.semesterStart)

    companion object {
        const val FORMAT_VERSION = 2

        @kotlinx.serialization.ExperimentalSerializationApi
        private val jsonc = Json {
            allowComments = true
            allowTrailingComma = true
        }

        /** 解析 schedule.jsonc 文本（JSONC：允许注释与尾逗号）。 */
        @OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        fun parse(text: String): Schedule = jsonc.decodeFromString(text)
    }
}

@Serializable
data class Meta(
    val name: String,
    /** "YYYY-MM-DD"，学期第一周周一的日期。 */
    val semesterStart: String,
    /** 默认使用的时间表 id，必须存在于 timeLayouts。 */
    val defaultTimeLayout: String,
)

/** 时间表中的一个时间点（一节课或一个休息时段）。 */
@Serializable
data class TimeEntry(
    /** 时间点 id，同一时间表内唯一，也是 grid 的 key。 */
    val id: String,
    /** 显示名。 */
    val name: String,
    /** "class" | "break"。 */
    val type: String,
    /** "HH:MM"，24 小时制本地时间。 */
    val start: String,
    val end: String,
) {
    val startTime: LocalTime get() = LocalTime.parse(start, HH_MM)
    val endTime: LocalTime get() = LocalTime.parse(end, HH_MM)

    companion object {
        const val TYPE_CLASS = "class"
        const val TYPE_BREAK = "break"
    }
}

/** 一套作息时间表。 */
@Serializable
data class TimeLayout(
    /** 显示名，必填。 */
    val name: String,
    /** 时间点，按 start 升序排列。 */
    val entries: List<TimeEntry>,
) {
    init {
        val seenIds = mutableSetOf<String>()
        var previousStart: LocalTime? = null
        for (entry in entries) {
            require(seenIds.add(entry.id)) {
                "时间表「$name」中 entry id 重复: ${entry.id}"
            }
            require(entry.type == TimeEntry.TYPE_CLASS || entry.type == TimeEntry.TYPE_BREAK) {
                "时间表「$name」中 entry ${entry.id} 的 type 非法: ${entry.type}（仅允许 class / break）"
            }
            require(entry.startTime < entry.endTime) {
                "时间表「$name」中 entry ${entry.id} 的 start 必须早于 end: ${entry.start} - ${entry.end}"
            }
            val start = entry.startTime
            previousStart?.let {
                require(it <= start) {
                    "时间表「$name」中 entries 必须按 start 非递减排列，entry ${entry.id} 的 start 为 ${entry.start}"
                }
            }
            previousStart = start
        }
    }
}

@Serializable
data class Subject(
    val name: String,
    val color: String,
    val teacher: String? = null,
    /** 默认教室，可被 grid 规则的 location 覆盖。 */
    val location: String? = null,
)

@Serializable
data class Rule(
    /** 逗号分隔的周次与闭区间，如 "1-8,10,12-16"。 */
    val weeks: String,
    /** "odd" | "even"，null = 不限制单双周。 */
    val weekParity: String? = null,
    val subject: String,
    /** 覆盖科目的默认教室。 */
    val location: String? = null,
) {
    /** 周次区间列表（闭区间）。 */
    val weekRanges: List<IntRange> get() = parseWeeks(weeks)

    fun matches(week: Int): Boolean {
        val inRange = weekRanges.any { week in it }
        if (!inRange) return false
        return when (weekParity) {
            null -> true
            "odd" -> week % 2 == 1
            "even" -> week % 2 == 0
            else -> false
        }
    }
}

/** 解析 "1-8,10,12-16" 形式的周次表达式为闭区间列表。 */
fun parseWeeks(weeks: String): List<IntRange> =
    weeks.split(',').map { part ->
        val p = part.trim()
        val dash = p.indexOf('-')
        if (dash < 0) {
            val w = p.toInt()
            w..w
        } else {
            p.substring(0, dash).toInt()..p.substring(dash + 1).toInt()
        }
    }

/** 当前课 / 下一课的求值结果。 */
data class Evaluation(
    val week: Int,
    val current: ClassEntry?,
    val currentBreak: BreakEntry?,
    val next: ClassEntry?,
)

/** 一节有课的格子。 */
data class ClassEntry(
    /** 时间点 id（字符串，grid 的 key）。 */
    val slot: String,
    /** 当前时间表中该 entry 的 name。 */
    val slotName: String,
    /** 科目 id（subjects 字典的 key）。 */
    val subject: String,
    /** 解析后的教室：规则 location 优先，其次科目默认 location，否则 null。 */
    val location: String?,
)

/** 当前所在的休息时段。 */
data class BreakEntry(
    val id: String,
    val name: String,
    val start: String,
    val end: String,
)

private val HH_MM: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")

/**
 * 周次：第 1 周 = 包含 semesterStart 的那一周（每 7 天一周）。
 * 早于 semesterStart 一律按第 1 周处理。
 */
fun weekNumber(at: LocalDate, semesterStart: LocalDate): Int {
    val days = ChronoUnit.DAYS.between(semesterStart, at)
    if (days < 0) return 1
    return (days / 7).toInt() + 1
}

private val DAY_KEYS = arrayOf("mon", "tue", "wed", "thu", "fri", "sat", "sun")

/**
 * 在给定时刻求值课表：周次、当前课、当前休息时段、下一课。
 *
 * [layoutId] 缺省时使用 meta.defaultTimeLayout。
 *
 * 语义（docs/format.md）：
 * - 时间点起点闭、终点开；
 * - 落在 break 内时 current = null、currentBreak 为该 break；
 * - 格子内规则按序取第一条命中；
 * - 下一课只考察今天、start > t 且 type == class 的 entry，break 跳过，不跨天。
 */
fun currentAndNext(
    schedule: Schedule,
    at: OffsetDateTime,
    layoutId: String? = null,
): Evaluation {
    val date = at.toLocalDate()
    val time = at.toLocalTime()
    val week = weekNumber(date, schedule.semesterStart)

    val layoutKey = layoutId ?: schedule.meta.defaultTimeLayout
    val layout = schedule.timeLayouts[layoutKey]
        ?: error("课表中不存在时间表: $layoutKey")

    val dayKey = DAY_KEYS[date.dayOfWeek.value - DayOfWeek.MONDAY.value]
    val dayGrid = schedule.grid[dayKey].orEmpty()

    fun entryFor(entry: TimeEntry): ClassEntry? {
        val rules = dayGrid[entry.id].orEmpty()
        val rule = rules.firstOrNull { it.matches(week) } ?: return null
        val subject = schedule.subjects[rule.subject]
            ?: error("grid 引用了不存在的科目: ${rule.subject}")
        return ClassEntry(
            slot = entry.id,
            slotName = entry.name,
            subject = rule.subject,
            location = rule.location ?: subject.location,
        )
    }

    // 当前时段：start <= t < end，起点闭终点开
    val currentEntry = layout.entries.firstOrNull {
        it.startTime <= time && time < it.endTime
    }
    val current: ClassEntry?
    val currentBreak: BreakEntry?
    when {
        currentEntry == null -> {
            current = null
            currentBreak = null
        }
        currentEntry.type == TimeEntry.TYPE_BREAK -> {
            current = null
            currentBreak = BreakEntry(
                id = currentEntry.id,
                name = currentEntry.name,
                start = currentEntry.start,
                end = currentEntry.end,
            )
        }
        else -> {
            current = entryFor(currentEntry)
            currentBreak = null
        }
    }

    // 下一课：今天 start > t 的 class entry 中，第一个有命中规则的格子
    val next = layout.entries
        .filter { it.type == TimeEntry.TYPE_CLASS && it.startTime > time }
        .firstNotNullOfOrNull { entryFor(it) }

    return Evaluation(
        week = week,
        current = current,
        currentBreak = currentBreak,
        next = next,
    )
}
