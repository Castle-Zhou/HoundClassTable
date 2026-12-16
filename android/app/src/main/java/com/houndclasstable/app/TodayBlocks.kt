package com.houndclasstable.app

import com.houndclasstable.core.ClassEntry
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.Subject
import com.houndclasstable.core.blockSlots
import com.houndclasstable.core.classEntries
import com.houndclasstable.core.dayLayout
import com.houndclasstable.core.layoutIdFor
import com.houndclasstable.core.resolveEntry

data class TodayBlockSegment(
    val id: String,
    val startMinutes: Int,
    val endMinutes: Int,
)

/** 某一天的一个课程块；连堂只出现一次。 */
data class TodayBlock(
    val id: String,
    val title: String,
    val start: String,
    val end: String,
    val startMinutes: Int,
    val endMinutes: Int,
    val segments: List<TodayBlockSegment>,
    val entry: ClassEntry,
    val subject: Subject?,
    val isCurrent: Boolean,
)

/** 当天节次标题，例如“第1节”或连堂的“第5-6节”。 */
fun blockTitle(schedule: Schedule, dayKey: String, week: Int, entry: ClassEntry): String {
    if (entry.span <= 1) return entry.slotName
    val layout = dayLayout(schedule, dayKey, week) ?: return entry.slotName
    val entries = classEntries(layout)
    val startIndex = entries.indexOfFirst { it.id == entry.blockStart }
    if (startIndex < 0) return entry.slotName
    val endIndex = minOf(startIndex + entry.span - 1, entries.lastIndex)
    val firstName = entries[startIndex].name
    val lastName = entries[endIndex].name
    val first = firstName.filter { it.isDigit() }
    val last = lastName.filter { it.isDigit() }
    return if (first.isNotEmpty() && last.isNotEmpty()) {
        "第${first}-${last}节"
    } else {
        "$firstName–$lastName"
    }
}

/** 按当天生效时间表构造课程块（连堂合并，含各节时间段）。 */
fun todayBlocks(schedule: Schedule, dayKey: String, week: Int, nowMinute: Int): List<TodayBlock> {
    val layout = dayLayout(schedule, dayKey, week) ?: return emptyList()
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val seen = mutableSetOf<String>()
    val result = mutableListOf<TodayBlock>()

    for (layoutEntry in classEntries(layout)) {
        val resolved = resolveEntry(schedule, dayKey, layoutEntry.id, week, layoutId) ?: continue
        if (!seen.add(resolved.blockStart)) continue

        val slots = blockSlots(schedule, resolved, dayKey, week, layoutId)
        val blockEntries = slots.mapNotNull { id -> layout.entries.firstOrNull { it.id == id } }
        val segments = blockEntries.mapNotNull { item ->
            val start = minutesOfDay(item.start)
            val end = minutesOfDay(item.end)
            if (end > start) TodayBlockSegment(item.id, start, end) else null
        }
        val start = blockEntries.firstOrNull()?.start ?: layoutEntry.start
        val end = blockEntries.lastOrNull()?.end ?: layoutEntry.end
        val startMinutes = segments.firstOrNull()?.startMinutes ?: minutesOfDay(start)
        val endMinutes = segments.lastOrNull()?.endMinutes ?: minutesOfDay(end)

        result += TodayBlock(
            id = resolved.blockStart,
            title = blockTitle(schedule, dayKey, week, resolved),
            start = start,
            end = end,
            startMinutes = startMinutes,
            endMinutes = endMinutes,
            segments = segments,
            entry = resolved,
            subject = schedule.subjects[resolved.subject],
            isCurrent = startMinutes <= nowMinute && nowMinute < endMinutes,
        )
    }
    return result.sortedBy { it.startMinutes }
}

fun minutesOfDay(value: String): Int {
    val parts = value.split(":")
    val hour = parts.getOrNull(0)?.toIntOrNull() ?: 0
    val minute = parts.getOrNull(1)?.toIntOrNull() ?: 0
    return hour * 60 + minute
}
