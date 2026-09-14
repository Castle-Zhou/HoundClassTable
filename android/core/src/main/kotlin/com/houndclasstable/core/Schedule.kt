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
    val timeSlots: List<TimeSlot>,
    val subjects: Map<String, Subject>,
    val grid: Map<String, List<List<Rule>>>,
) {
    init {
        require(formatVersion == FORMAT_VERSION) {
            "不支持的 formatVersion: $formatVersion（当前仅支持 $FORMAT_VERSION）"
        }
    }

    /** meta.semesterStart 解析为日期，第 1 周第 1 天。 */
    val semesterStart: LocalDate get() = LocalDate.parse(meta.semesterStart)

    companion object {
        const val FORMAT_VERSION = 1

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
)

@Serializable
data class TimeSlot(
    val name: String,
    /** "HH:MM"，24 小时制本地时间。 */
    val start: String,
    val end: String,
) {
    val startTime: LocalTime get() = LocalTime.parse(start, HH_MM)
    val endTime: LocalTime get() = LocalTime.parse(end, HH_MM)

    private companion object {
        val HH_MM: DateTimeFormatter = DateTimeFormatter.ofPattern("HH:mm")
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
    val next: ClassEntry?,
)

/** 一节有课的格子。 */
data class ClassEntry(
    /** 节次数字，从 1 开始。 */
    val slot: Int,
    /** 科目 id（subjects 字典的 key）。 */
    val subject: String,
    /** 解析后的教室：规则 location 优先，其次科目默认 location，否则 null。 */
    val location: String?,
)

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
 * 在给定时刻求值课表：周次、当前课、下一课。
 *
 * 语义（docs/format.md）：
 * - 时间槽起点闭、终点开；
 * - 格子内规则按序取第一条命中；
 * - 下一课只在今天的后续节次里找，不跨天；正在上课时也从当前节次之后开始找。
 */
fun currentAndNext(schedule: Schedule, at: OffsetDateTime): Evaluation {
    val date = at.toLocalDate()
    val time = at.toLocalTime()
    val week = weekNumber(date, schedule.semesterStart)

    val dayKey = DAY_KEYS[date.dayOfWeek.value - DayOfWeek.MONDAY.value]
    val dayGrid = schedule.grid[dayKey].orEmpty()

    fun entryAt(slotIndex: Int): ClassEntry? {
        val rules = dayGrid.getOrNull(slotIndex).orEmpty()
        val rule = rules.firstOrNull { it.matches(week) } ?: return null
        val subject = schedule.subjects[rule.subject]
            ?: error("grid 引用了不存在的科目: ${rule.subject}")
        return ClassEntry(
            slot = slotIndex + 1,
            subject = rule.subject,
            location = rule.location ?: subject.location,
        )
    }

    // 当前节次：start <= t < end，起点闭终点开
    val currentSlotIndex = schedule.timeSlots.indexOfFirst {
        it.startTime <= time && time < it.endTime
    }
    val current = if (currentSlotIndex >= 0) entryAt(currentSlotIndex) else null

    // 下一课：今天当前时刻之后开始的节次中，第一个有命中规则的格子
    val next = schedule.timeSlots.indices
        .filter { schedule.timeSlots[it].startTime > time }
        .firstNotNullOfOrNull { entryAt(it) }

    return Evaluation(week = week, current = current, next = next)
}
