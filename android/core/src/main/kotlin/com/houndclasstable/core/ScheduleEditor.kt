package com.houndclasstable.core

/** 某天某周实际生效的时间表；课表或规则缺失时返回 null。 */
fun dayLayout(schedule: Schedule, dayKey: String, week: Int): TimeLayout? =
    schedule.timeLayouts[layoutIdFor(schedule, dayKey, week)]

/** 时间表中的 class 时间点，按顺序排列。 */
fun classEntries(layout: TimeLayout): List<TimeEntry> =
    layout.entries.filter { it.type == TimeEntry.TYPE_CLASS }

/**
 * 覆盖解析：求某天某 class 时间点在第 [week] 周的课程。
 * 语义与 `currentAndNext` 一致：先找更早的 span 锚点，再找该节自己的规则。
 */
fun resolveEntry(
    schedule: Schedule,
    dayKey: String,
    slotId: String,
    week: Int,
    layoutId: String? = null,
): ClassEntry? {
    val selectedLayoutId = layoutId ?: layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[selectedLayoutId] ?: return null
    val entries = classEntries(layout)
    val x = entries.indexOfFirst { it.id == slotId }
    if (x < 0) return null
    val target = entries[x]

    for (anchorIndex in x - 1 downTo 0) {
        val anchor = entries[anchorIndex]
        for (rule in schedule.grid[dayKey]?.get(anchor.id).orEmpty()) {
            if (!rule.matches(week) || rule.span <= x - anchorIndex) continue
            val covered = coveredClassIndices(entries, anchorIndex, rule.span) ?: continue
            if (x !in covered) continue
            val subject = schedule.subjects[rule.subject] ?: continue
            return ClassEntry(
                slot = slotId,
                slotName = target.name,
                blockStart = anchor.id,
                span = rule.span,
                subject = rule.subject,
                location = rule.location ?: subject.location,
            )
        }
    }

    for (rule in schedule.grid[dayKey]?.get(slotId).orEmpty()) {
        if (!rule.matches(week)) continue
        val subject = schedule.subjects[rule.subject] ?: continue
        return ClassEntry(
            slot = slotId,
            slotName = target.name,
            blockStart = slotId,
            span = rule.span,
            subject = rule.subject,
            location = rule.location ?: subject.location,
        )
    }
    return null
}

/** 连堂块包含的 class 时间点 id；span == 1 或无法解析时只含当前节。 */
fun blockSlots(
    schedule: Schedule,
    entry: ClassEntry,
    dayKey: String,
    week: Int,
    layoutId: String? = null,
): List<String> {
    val selectedLayoutId = layoutId ?: layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[selectedLayoutId] ?: return listOf(entry.slot)
    val entries = classEntries(layout)
    val start = entries.indexOfFirst { it.id == entry.blockStart }
    if (start < 0) return listOf(entry.slot)
    return entries.drop(start).take(entry.span.coerceAtLeast(1)).map { it.id }
}

/** 从 [slotId] 起最多能连续覆盖多少个 class 时间点；遇到打断型 break 停止。 */
fun maxSpan(schedule: Schedule, layoutId: String, slotId: String): Int {
    val layout = schedule.timeLayouts[layoutId] ?: return 0
    val anchorIndex = layout.entries.indexOfFirst { it.id == slotId }
    if (anchorIndex < 0 || layout.entries[anchorIndex].type != TimeEntry.TYPE_CLASS) return 0

    var count = 0
    for (entry in layout.entries.drop(anchorIndex)) {
        when {
            entry.type == TimeEntry.TYPE_CLASS -> count += 1
            entry.type == TimeEntry.TYPE_BREAK && entry.interruptsSpan -> return count
        }
    }
    return count
}

private fun coveredClassIndices(
    entries: List<TimeEntry>,
    anchorIndex: Int,
    span: Int,
): List<Int>? {
    val result = mutableListOf<Int>()
    for (index in anchorIndex until entries.size) {
        if (entries[index].type != TimeEntry.TYPE_CLASS) continue
        result += index
        if (result.size == span) return result
    }
    return null
}

/**
 * 不可变课表的编辑辅助。每次修改都构造新的 [Schedule]，
 * 复用数据类构造器里的结构/span 校验；失败时 [schedule] 保持原值。
 */
class ScheduleEditor(initial: Schedule) {
    var schedule: Schedule = initial
        private set

    /** 覆盖某天某时间点的完整规则数组；空数组表示删除该格子。 */
    fun setRules(dayKey: String, slotId: String, rules: List<Rule>) {
        val grid = schedule.grid.toMutableMap()
        val cells = grid[dayKey].orEmpty().toMutableMap()
        if (rules.isEmpty()) {
            cells.remove(slotId)
            if (cells.isEmpty()) grid.remove(dayKey) else grid[dayKey] = cells
        } else {
            cells[slotId] = rules
            grid[dayKey] = cells
        }
        schedule = schedule.copy(grid = grid)
    }

    /** 新增或覆盖科目。科目 id 在 UI 中视为不可变。 */
    fun upsertSubject(id: String, subject: Subject) {
        require(id.isNotBlank()) { "科目 id 不能为空" }
        schedule = schedule.copy(subjects = schedule.subjects + (id to subject))
    }

    /** 删除未被任何格子引用的科目。 */
    fun deleteSubject(id: String) {
        val count = referenceCountForSubject(id)
        require(count == 0) { "科目 $id 仍被 $count 条课表规则引用，不能删除" }
        schedule = schedule.copy(subjects = schedule.subjects - id)
    }

    /** 替换整套时间表与默认时间表 id。 */
    fun replaceTimeLayouts(layouts: Map<String, TimeLayout>, defaultLayoutId: String) {
        schedule = schedule.copy(
            meta = schedule.meta.copy(defaultTimeLayout = defaultLayoutId),
            timeLayouts = layouts,
        )
    }

    /** 替换某星期的 dayLayouts 规则；空数组表示删除该星期配置。 */
    fun replaceDayLayouts(dayKey: String, rules: List<DayLayoutRule>) {
        val dayLayouts = schedule.dayLayouts.toMutableMap()
        if (rules.isEmpty()) dayLayouts.remove(dayKey) else dayLayouts[dayKey] = rules
        schedule = schedule.copy(dayLayouts = dayLayouts)
    }

    fun referenceCountForSubject(id: String): Int =
        schedule.grid.values.sumOf { cells ->
            cells.values.sumOf { rules -> rules.count { it.subject == id } }
        }

    fun referenceCountForEntry(id: String): Int =
        schedule.grid.values.sumOf { cells -> cells[id].orEmpty().size }
}
