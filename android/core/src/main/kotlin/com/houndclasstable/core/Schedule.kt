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
    /** 按星期配置的时间表规则；省略 = 全部使用 meta.defaultTimeLayout。 */
    val dayLayouts: Map<String, List<DayLayoutRule>> = emptyMap(),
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
        validateDayLayouts()
        validateSpanRules()
    }

    /** 校验 dayLayouts 的星期 key 与 layout 引用，与规则当前是否会命中无关。 */
    private fun validateDayLayouts() {
        for ((dayKey, rules) in dayLayouts) {
            require(dayKey in DAY_KEYS) {
                "dayLayouts 中的星期 key 非法: $dayKey（仅允许 mon..sun）"
            }
            for (rule in rules) {
                require(rule.layout in timeLayouts) {
                    "dayLayouts[$dayKey] 引用了不存在的时间表: ${rule.layout}"
                }
            }
        }
    }

    /**
     * 校验所有 span > 1 的规则：锚点在每一套时间表中都必须是 class 时间点，
     * 之后有足够的 class 时间点，且中间没有打断型 break。
     */
    private fun validateSpanRules() {
        for (cells in grid.values) {
            for ((anchorId, rules) in cells) {
                for (rule in rules) {
                    if (rule.span <= 1) continue
                    for ((layoutId, layout) in timeLayouts) {
                        validateSpanRule(layoutId, layout, anchorId, rule.span)
                    }
                }
            }
        }
    }

    private fun validateSpanRule(layoutId: String, layout: TimeLayout, anchorId: String, span: Int) {
        val anchorIndex = layout.entries.indexOfFirst { it.id == anchorId }
        require(anchorIndex >= 0) {
            "时间表「$layoutId」中不存在连堂规则锚点 $anchorId"
        }
        val anchor = layout.entries[anchorIndex]
        require(anchor.type == TimeEntry.TYPE_CLASS) {
            "时间表「$layoutId」中连堂规则锚点 $anchorId 不是 class 时间点（type=${anchor.type}）"
        }
        var classCount = 0
        for (index in anchorIndex until layout.entries.size) {
            val entry = layout.entries[index]
            if (entry.type == TimeEntry.TYPE_CLASS) {
                classCount++
                if (classCount == span) return
            } else {
                require(!entry.interruptsSpan) {
                    "时间表「$layoutId」中锚点 $anchorId 的 span: $span 跨过了打断型 break ${entry.id}"
                }
            }
        }
        throw IllegalArgumentException(
            "时间表「$layoutId」中锚点 $anchorId 之后只有 $classCount 个 class 时间点，不足 span: $span"
        )
    }

    /** meta.semesterStart 解析为日期，第 1 周内的一天。 */
    val semesterStart: LocalDate get() = LocalDate.parse(meta.semesterStart)

    companion object {
        const val FORMAT_VERSION = 2

        @kotlinx.serialization.ExperimentalSerializationApi
        private val jsonc = Json {
            allowComments = true
            allowTrailingComma = true
            // 忽略当前内核不认识的字段，保证带新增字段的文件向前兼容。
            ignoreUnknownKeys = true
        }

        /** 解析 schedule.jsonc 文本（JSONC：允许注释与尾逗号）。 */
        @OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        fun parse(text: String): Schedule = jsonc.decodeFromString(text)
    }
}

@Serializable
data class Meta(
    val name: String,
    /** "YYYY-MM-DD"，学期第一周内的一天（不必是周一）。 */
    val semesterStart: String,
    /** 默认使用的时间表 id，必须存在于 timeLayouts。 */
    val defaultTimeLayout: String,
)

/**
 * dayLayouts 中某一天的一条规则：命中时当天改用 [layout]。
 * 按数组顺序取第一条命中当前周的规则。
 */
@Serializable
data class DayLayoutRule(
    /** 逗号分隔的周次与闭区间，如 "1-8,10,12-16"，语法与 grid 规则的 weeks 相同。 */
    val weeks: String,
    /** "odd" | "even"，null = 不限制单双周。 */
    val weekParity: String? = null,
    /** 时间表 id，必须存在于 timeLayouts。 */
    val layout: String,
) {
    init {
        // 加载时即校验 weeks 语法，避免坏规则潜伏到求值阶段。
        parseWeeks(weeks)
        require(weekParity == null || weekParity == WEEK_PARITY_ODD || weekParity == WEEK_PARITY_EVEN) {
            "dayLayouts 规则的 weekParity 非法: $weekParity（仅允许 odd / even）"
        }
    }

    /** 周次区间列表（闭区间）。 */
    val weekRanges: List<IntRange> get() = parseWeeks(weeks)

    fun matches(week: Int): Boolean = matchesWeek(week, weekRanges, weekParity)
}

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
    /**
     * 仅对 break 有意义：true（默认）= 打断型 break，连堂不能跨过；
     * false = 普通短课间，允许连堂跨过。class 时间点上忽略。
     */
    val interruptsSpan: Boolean = true,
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
    /** 可选简称；省略时由 UI 自行缩写。 */
    val shortName: String? = null,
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
    /** 从锚点起连续覆盖的 class 时间点数，默认 1；必须 >= 1。 */
    val span: Int = 1,
) {
    init {
        require(span >= 1) { "规则的 span 必须 >= 1: $span" }
        parseWeeks(weeks)
    }

    /** 周次区间列表（闭区间）。 */
    val weekRanges: List<IntRange> get() = parseWeeks(weeks)

    fun matches(week: Int): Boolean = matchesWeek(week, weekRanges, weekParity)
}

/** 周次落在 [weekRanges] 内，且满足 [weekParity]（null = 不限单双周）。 */
private fun matchesWeek(week: Int, weekRanges: List<IntRange>, weekParity: String?): Boolean {
    if (weekRanges.none { week in it }) return false
    return when (weekParity) {
        null -> true
        WEEK_PARITY_ODD -> week % 2 == 1
        WEEK_PARITY_EVEN -> week % 2 == 0
        else -> false
    }
}

private const val WEEK_PARITY_ODD = "odd"
private const val WEEK_PARITY_EVEN = "even"

/** 解析 "1-8,10,12-16" 形式的周次表达式为闭区间列表；语法非法时抛 IllegalArgumentException。 */
fun parseWeeks(weeks: String): List<IntRange> {
    require(weeks.isNotBlank()) { "weeks 不能为空" }
    return weeks.split(',').map { part ->
        val p = part.trim()
        require(p.isNotEmpty()) { "weeks 含有空项: \"$weeks\"" }
        val dash = p.indexOf('-')
        if (dash < 0) {
            val w = p.toIntOrNull()
            require(w != null && w >= 1) { "weeks 中的周次非法: \"$p\"（应为 >= 1 的整数）" }
            w..w
        } else {
            val lo = p.substring(0, dash).trim().toIntOrNull()
            val hi = p.substring(dash + 1).trim().toIntOrNull()
            require(lo != null && hi != null && lo >= 1 && lo <= hi) {
                "weeks 中的区间非法: \"$p\"（应为 a-b，且 1 <= a <= b）"
            }
            lo..hi
        }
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
    /** 连堂起点 id；非连堂时等于 slot。 */
    val blockStart: String,
    /** 该规则覆盖的连续 class 时间点数；非连堂时为 1。 */
    val span: Int,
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
 * 周次：第 1 周 = 包含 semesterStart 的那一周（周一起算），
 * `w = floor((at - 第1周周一) / 7 天) + 1`。
 * 早于第 1 周周一的一律按第 1 周处理。
 */
fun weekNumber(at: LocalDate, semesterStart: LocalDate): Int {
    // DayOfWeek.value：周一 = 1 … 周日 = 7。
    val weekOneMonday = semesterStart.minusDays((semesterStart.dayOfWeek.value - 1).toLong())
    val days = ChronoUnit.DAYS.between(weekOneMonday, at)
    return maxOf(1, (days / 7).toInt() + 1)
}

private val DAY_KEYS = arrayOf("mon", "tue", "wed", "thu", "fri", "sat", "sun")

/**
 * 选出 [dayKey] 在第 [week] 周使用的当天时间表 id。
 *
 * 按数组顺序取 `dayLayouts[dayKey]` 中第一条命中的规则；该天未配置、
 * 数组为空或没有规则命中时回退 `meta.defaultTimeLayout`。
 */
fun layoutIdFor(schedule: Schedule, dayKey: String, week: Int): String =
    schedule.dayLayouts[dayKey].orEmpty()
        .firstOrNull { it.matches(week) }
        ?.layout
        ?: schedule.meta.defaultTimeLayout

/** 覆盖解析的中间结果：一节课程及其所在连堂块。 */
private data class ResolvedLesson(
    val entry: TimeEntry,
    val subject: String,
    val location: String?,
    val blockStart: String,
    val span: Int,
    /** 连堂块最后一个 class 时间点在 entries 中的下标。 */
    val blockEndIndex: Int,
) {
    fun toClassEntry(): ClassEntry = ClassEntry(
        slot = entry.id,
        slotName = entry.name,
        blockStart = blockStart,
        span = span,
        subject = subject,
        location = location,
    )
}

/**
 * 在给定时刻求值课表：周次、当前课、当前休息时段、下一课。
 *
 * [layoutId] 显式指定时优先使用该时间表；缺省时按当天（星期 + 周次）查 `dayLayouts`，
 * 没有规则命中则回退 `meta.defaultTimeLayout`。
 *
 * 语义（docs/format.md）：
 * - 时间点起点闭、终点开；
 * - 落在 break 内时 current = null、currentBreak 为该 break；
 * - 覆盖解析：先由近到远找 X 之前能覆盖 X 的 span 规则，否则用 X 自己的第一条命中规则；
 * - 下一课：current 非空时跳过整个连堂块，否则从 t 所在 entry 之后扫描；
 * - break 跳过，不跨天。
 */
fun currentAndNext(
    schedule: Schedule,
    at: OffsetDateTime,
    layoutId: String? = null,
): Evaluation {
    val date = at.toLocalDate()
    val time = at.toLocalTime()
    val week = weekNumber(date, schedule.semesterStart)
    val dayKey = DAY_KEYS[date.dayOfWeek.value - DayOfWeek.MONDAY.value]

    // 显式选择 > dayLayouts 当天第一条命中 > meta.defaultTimeLayout
    val layoutKey = layoutId ?: layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[layoutKey]
        ?: error("课表中不存在时间表: $layoutKey")
    val entries = layout.entries

    val dayGrid = schedule.grid[dayKey].orEmpty()

    /** 从 [anchorIndex] 起连续 [span] 个 class 时间点的下标；不足时返回 null。 */
    fun coveredClassIndices(anchorIndex: Int, span: Int): List<Int>? {
        val indices = mutableListOf<Int>()
        for (index in anchorIndex until entries.size) {
            if (entries[index].type != TimeEntry.TYPE_CLASS) continue
            indices += index
            if (indices.size == span) return indices
        }
        return null
    }

    fun lessonAt(
        xIndex: Int,
        blockStart: String,
        rule: Rule,
        blockEndIndex: Int,
    ): ResolvedLesson {
        val subject = schedule.subjects[rule.subject]
            ?: error("grid 引用了不存在的科目: ${rule.subject}")
        return ResolvedLesson(
            entry = entries[xIndex],
            subject = rule.subject,
            location = rule.location ?: subject.location,
            blockStart = blockStart,
            span = rule.span,
            blockEndIndex = blockEndIndex,
        )
    }

    /** 覆盖解析：求 class 时间点 [xIndex] 本周的课程，无课返回 null。 */
    fun resolve(xIndex: Int): ResolvedLesson? {
        // 1. X 之前的锚点由近到远；只有 span >= 2 的规则能覆盖其他时间点。
        for (anchorIndex in xIndex - 1 downTo 0) {
            val anchor = entries[anchorIndex]
            if (anchor.type != TimeEntry.TYPE_CLASS) continue
            for (rule in dayGrid[anchor.id].orEmpty()) {
                if (rule.span < 2 || !rule.matches(week)) continue
                val covered = coveredClassIndices(anchorIndex, rule.span) ?: continue
                if (xIndex in covered) {
                    return lessonAt(xIndex, anchor.id, rule, covered.last())
                }
            }
        }

        // 2. X 自己的规则：按数组顺序取第一条命中。
        val x = entries[xIndex]
        val rule = dayGrid[x.id].orEmpty().firstOrNull { it.matches(week) } ?: return null
        val covered = coveredClassIndices(xIndex, rule.span)
            ?: error("时间表「$layoutKey」中 ${x.id} 的 span: ${rule.span} 缺少足够的 class 时间点")
        return lessonAt(xIndex, x.id, rule, covered.last())
    }

    fun firstLessonFrom(startIndexExclusive: Int): ClassEntry? {
        for (index in startIndexExclusive until entries.size) {
            if (entries[index].type != TimeEntry.TYPE_CLASS) continue
            resolve(index)?.let { return it.toClassEntry() }
        }
        return null
    }

    // 当前时段：start <= t < end，起点闭终点开
    val currentIndex = entries.indexOfFirst { it.startTime <= time && time < it.endTime }
    val currentEntry = entries.getOrNull(currentIndex)
    val currentLesson: ResolvedLesson?
    val currentBreak: BreakEntry?
    when {
        currentEntry == null -> {
            currentLesson = null
            currentBreak = null
        }
        currentEntry.type == TimeEntry.TYPE_BREAK -> {
            currentLesson = null
            currentBreak = BreakEntry(
                id = currentEntry.id,
                name = currentEntry.name,
                start = currentEntry.start,
                end = currentEntry.end,
            )
        }
        else -> {
            currentLesson = resolve(currentIndex)
            currentBreak = null
        }
    }

    // 下一课：current 非空时跳过连堂块剩余节次；否则从 t 所在 entry 之后扫描。
    val next = when {
        currentLesson != null -> firstLessonFrom(currentLesson.blockEndIndex + 1)
        currentIndex >= 0 -> firstLessonFrom(currentIndex + 1)
        else -> {
            val startIndex = entries.indexOfFirst { it.startTime > time }
            if (startIndex < 0) null else firstLessonFrom(startIndex)
        }
    }

    return Evaluation(
        week = week,
        current = currentLesson?.toClassEntry(),
        currentBreak = currentBreak,
        next = next,
    )
}
