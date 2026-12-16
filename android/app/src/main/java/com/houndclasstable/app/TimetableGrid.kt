package com.houndclasstable.app

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.houndclasstable.core.ClassEntry
import com.houndclasstable.core.Evaluation
import com.houndclasstable.core.GridTimeline
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.TimeEntry
import com.houndclasstable.core.TimelineInterval
import com.houndclasstable.core.TimelinePlacement
import com.houndclasstable.core.TimelineSegment
import com.houndclasstable.core.blockSlots
import com.houndclasstable.core.classEntries
import com.houndclasstable.core.dayLayout
import com.houndclasstable.core.layoutIdFor
import com.houndclasstable.core.resolveEntry

private val WideTimeColumnWidth: Dp = 60.dp
private val CompactTimeColumnWidth: Dp = 52.dp
private val MinDayColumnWidth: Dp = 40.dp
private val HeaderHeight: Dp = 64.dp
private val DenseHeaderHeight: Dp = 56.dp
private const val NormalRowHeight = 76f
private const val NormalMinSegmentHeight = 40f
private const val DenseRowHeight = 60f
private const val DenseMinSegmentHeight = 32f

private data class BlockRender(
    val id: String,
    val tint: Color,
    val isCurrent: Boolean,
    val top: Float,
    val height: Float,
)

private fun intervalOf(entry: TimeEntry): TimelineInterval? {
    val start = entry.startTime.hour * 60 + entry.startTime.minute
    val end = entry.endTime.hour * 60 + entry.endTime.minute
    return if (start < end) TimelineInterval(start, end) else null
}

private fun placementFor(entry: TimeEntry, timeline: GridTimeline): TimelinePlacement? {
    val interval = intervalOf(entry) ?: return null
    return timeline.placement(interval.start, interval.end)
}

private fun buildTimeline(schedule: Schedule, week: Int, dense: Boolean): GridTimeline {
    val base = schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.entries.orEmpty()
        .filter { it.type == TimeEntry.TYPE_CLASS }
        .mapNotNull(::intervalOf)
    val others = mutableListOf<TimelineInterval>()
    DAY_KEYS.forEach { dayKey ->
        dayLayout(schedule, dayKey, week)?.let { layout ->
            classEntries(layout).forEach { entry ->
                intervalOf(entry)?.let { others += it }
            }
        }
    }
    return GridTimeline(
        base = base,
        others = others,
        rowHeight = if (dense) DenseRowHeight else NormalRowHeight,
        minimumSegmentHeight = if (dense) DenseMinSegmentHeight else NormalMinSegmentHeight,
    )
}

/** 星期 × 节次的原子时间轴网格，左侧显示今天作息的节次，课程块按实际时间跨行。 */
@Composable
fun TimetableGrid(
    schedule: Schedule,
    week: Int,
    currentWeek: Int,
    todayKey: String,
    evaluation: Evaluation?,
    onCellClick: (dayKey: String, slotId: String) -> Unit,
    onHeaderClick: (dayKey: String) -> Unit,
    modifier: Modifier = Modifier,
    dense: Boolean = false,
) {
    val colors = paperColors()
    val timeline = remember(schedule, week, dense) { buildTimeline(schedule, week, dense) }
    val todayEntries = remember(schedule, week, todayKey) {
        dayLayout(schedule, todayKey, week)?.let { classEntries(it) } ?: emptyList()
    }
    val vertical = rememberScrollState()

    BoxWithConstraints(modifier = modifier) {
        val compact = (maxWidth - WideTimeColumnWidth) / 7f < 72.dp
        val timeColumnWidth = if (compact) CompactTimeColumnWidth else WideTimeColumnWidth
        val available = maxWidth - timeColumnWidth
        val dayWidth = maxOf(MinDayColumnWidth, available / 7f)
        val headerHeight = if (dense) DenseHeaderHeight else HeaderHeight
        val timelineHeight = timeline.totalHeight.dp

        Surface(
            modifier = Modifier.fillMaxSize(),
            shape = RoundedCornerShape(12.dp),
            color = colors.panel,
            border = BorderStroke(1.dp, colors.panelStroke),
            shadowElevation = 1.dp,
        ) {
            Column(modifier = Modifier.verticalScroll(vertical)) {
                Row(Modifier.height(headerHeight)) {
                    Box(
                        Modifier
                            .width(timeColumnWidth)
                            .fillMaxHeight()
                            .background(colors.chrome)
                    )
                    DAY_KEYS.forEachIndexed { index, dayKey ->
                        DayHeaderCell(
                            dayKey = dayKey,
                            week = week,
                            currentWeek = currentWeek,
                            todayKey = todayKey,
                            schedule = schedule,
                            width = dayWidth,
                            compact = compact,
                            colors = colors,
                            onClick = { onHeaderClick(dayKey) },
                        )
                    }
                }
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(0.5.dp)
                        .background(colors.rowLine),
                )

                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(timelineHeight)
                ) {
                    Canvas(Modifier.fillMaxSize()) {
                        val stroke = 0.5.dp.toPx()
                        val railWidth = timeColumnWidth.toPx()
                        val dayPx = dayWidth.toPx()
                        for (index in 1 until DAY_KEYS.size) {
                            val x = railWidth + index * dayPx
                            drawLine(
                                color = colors.hairline,
                                start = Offset(x, 0f),
                                end = Offset(x, size.height),
                                strokeWidth = stroke,
                            )
                        }
                        timeline.segments.forEachIndexed { index, segment ->
                            if (index > 0) {
                                val y = segment.top.dp.toPx()
                                drawLine(
                                    color = colors.rowLine,
                                    start = Offset(0f, y),
                                    end = Offset(size.width, y),
                                    strokeWidth = stroke,
                                )
                            }
                        }
                    }

                    Row(Modifier.fillMaxHeight()) {
                        TimeRail(
                            entries = todayEntries,
                            timeline = timeline,
                            colors = colors,
                            width = timeColumnWidth,
                        )
                        DAY_KEYS.forEach { dayKey ->
                            DayColumn(
                                schedule = schedule,
                                dayKey = dayKey,
                                week = week,
                                currentWeek = currentWeek,
                                todayKey = todayKey,
                                evaluation = evaluation,
                                timeline = timeline,
                                colors = colors,
                                width = dayWidth,
                                compact = compact,
                                dense = dense,
                                onCellClick = onCellClick,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DayHeaderCell(
    dayKey: String,
    week: Int,
    currentWeek: Int,
    todayKey: String,
    schedule: Schedule,
    width: Dp,
    compact: Boolean,
    colors: PaperColors,
    onClick: () -> Unit,
) {
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val layoutName = schedule.timeLayouts[layoutId]?.name
    val isDefault = layoutId == schedule.meta.defaultTimeLayout
    val isToday = week == currentWeek && dayKey == todayKey
    val index = DAY_KEYS.indexOf(dayKey)

    val background = if (isToday) {
        blendColors(
            MaterialTheme.colorScheme.primary,
            colors.chrome,
            if (isSystemInDarkTheme()) 0.14f else 0.10f,
        )
    } else {
        colors.chrome
    }
    Box(
        modifier = Modifier
            .width(width)
            .fillMaxHeight()
            .background(background)
            .clickable(onClick = onClick),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 2.dp, vertical = 3.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    weekdayLabel(dayKey),
                    fontSize = if (compact) 12.sp else 13.sp,
                    lineHeight = if (compact) 14.sp else 15.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                )
                if (isToday) {
                    Text(
                        if (compact) "今" else " 今天",
                        fontSize = if (compact) 8.sp else 10.sp,
                        lineHeight = if (compact) 10.sp else 12.sp,
                        fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        maxLines = 1,
                    )
                }
            }
            Text(
                dateLabel(schedule.meta.semesterStart, week, index),
                fontSize = if (compact) 10.sp else 11.sp,
                lineHeight = if (compact) 12.sp else 13.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
            )
            // 默认作息是常态，不再重复占一行；特殊作息只显示前两个字，避免被裁切。
            if (!isDefault && layoutName != null) {
                Text(
                    if (compact) layoutName.take(2) else layoutName,
                    fontSize = if (compact) 9.sp else 10.sp,
                    lineHeight = if (compact) 11.sp else 12.sp,
                    color = MaterialTheme.colorScheme.primary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .background(
                            MaterialTheme.colorScheme.primary.copy(alpha = 0.10f),
                            RoundedCornerShape(4.dp),
                        )
                        .padding(horizontal = 3.dp),
                )
            }
        }
    }
}

@Composable
private fun TimeRail(
    entries: List<TimeEntry>,
    timeline: GridTimeline,
    colors: PaperColors,
    width: Dp,
) {
    Box(
        Modifier
            .width(width)
            .height(timeline.totalHeight.dp)
            .background(colors.chrome)
    ) {
        entries.forEach { entry ->
            val placement = placementFor(entry, timeline) ?: return@forEach
            PeriodRailLabel(
                entry = entry,
                placement = placement,
                colors = colors,
                width = width,
                modifier = Modifier.offset(y = placement.top.dp),
            )
        }
    }
}

@Composable
private fun PeriodRailLabel(
    entry: TimeEntry,
    placement: TimelinePlacement,
    colors: PaperColors,
    width: Dp,
    modifier: Modifier = Modifier,
) {
    // 竖排：节次 / 开始 / 结束，手机和宽屏保持一致。
    Column(
        modifier = modifier
            .width(width)
            .padding(horizontal = 2.dp, vertical = 2.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            entry.name,
            fontSize = 10.sp,
            lineHeight = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurface,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            entry.start,
            fontSize = 9.sp,
            lineHeight = 10.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            softWrap = false,
        )
        Text(
            entry.end,
            fontSize = 9.sp,
            lineHeight = 10.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            softWrap = false,
        )
    }
}

@Composable
private fun DayColumn(
    schedule: Schedule,
    dayKey: String,
    week: Int,
    currentWeek: Int,
    todayKey: String,
    evaluation: Evaluation?,
    timeline: GridTimeline,
    colors: PaperColors,
    width: Dp,
    compact: Boolean,
    dense: Boolean,
    onCellClick: (String, String) -> Unit,
) {
    val layout = dayLayout(schedule, dayKey, week)
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val entries = layout?.let { classEntries(it) } ?: emptyList()
    val currentLesson = evaluation
        ?.takeIf { it.week == week && dayKey == todayKey }
        ?.current
    val activeSlots = currentLesson
        ?.let { blockSlots(schedule, it, dayKey, week, layoutId).toSet() }
        ?: emptySet()
    val hintSlots = mutableMapOf<String, String>()

    val blocks = entries.mapNotNull { entry ->
        val resolved = resolveEntry(schedule, dayKey, entry.id, week, layoutId) ?: return@mapNotNull null
        if (resolved.blockStart != entry.id) return@mapNotNull null
        val firstPlacement = placementFor(entry, timeline) ?: return@mapNotNull null
        val slots = blockSlots(schedule, resolved, dayKey, week, layoutId)
        val blockEntries = slots.mapNotNull { id -> entries.firstOrNull { it.id == id } }
        val lastEntry = blockEntries.lastOrNull()
        val lastPlacement = lastEntry?.let { placementFor(it, timeline) }
        val bottom = lastPlacement?.let { it.top + it.height }
            ?: (firstPlacement.top + firstPlacement.height)
        if (!compact && lastEntry != null) {
            blockHint(schedule, blockEntries)?.let { hintSlots[lastEntry.id] = it }
        }
        BlockRender(
            id = resolved.blockStart,
            tint = parseSubjectColor(schedule.subjects[resolved.subject]?.color),
            isCurrent = activeSlots.contains(resolved.blockStart),
            top = firstPlacement.top,
            height = maxOf(1f, bottom - firstPlacement.top),
        )
    }

    Box(
        Modifier
            .width(width)
            .height(timeline.totalHeight.dp)
    ) {
        blocks.forEach { block ->
            BlockBackground(
                block = block,
                colors = colors,
                onClick = { onCellClick(dayKey, block.id) },
            )
        }
        entries.forEach { entry ->
            val placement = placementFor(entry, timeline) ?: return@forEach
            PeriodCell(
                schedule = schedule,
                dayKey = dayKey,
                week = week,
                entry = entry,
                activeSlots = activeSlots,
                colors = colors,
                compact = compact,
                dense = dense,
                hint = hintSlots[entry.id],
                modifier = Modifier
                    .offset(y = placement.top.dp)
                    .height(placement.height.dp),
                onCellClick = onCellClick,
            )
        }
    }
}

@Composable
private fun BlockBackground(
    block: BlockRender,
    colors: PaperColors,
    onClick: () -> Unit,
) {
    val shape = RoundedCornerShape(10.dp)
    val fill = if (block.isCurrent) {
        block.tint
    } else {
        blendColors(block.tint, colors.panel, if (isSystemInDarkTheme()) 0.24f else 0.16f)
    }
    val modifier = Modifier
        .offset(y = block.top.dp)
        .fillMaxWidth()
        .height(block.height.dp)
        .padding(horizontal = 1.dp)
        .clip(shape)
        .background(fill)
    Box(modifier.clickable(onClick = onClick)) {
        if (!block.isCurrent) {
            Box(
                Modifier
                    .fillMaxHeight()
                    .width(4.dp)
                    .background(block.tint),
            )
        }
    }
}

@Composable
private fun PeriodCell(
    schedule: Schedule,
    dayKey: String,
    week: Int,
    entry: TimeEntry,
    activeSlots: Set<String>,
    colors: PaperColors,
    compact: Boolean,
    dense: Boolean,
    hint: String?,
    modifier: Modifier = Modifier,
    onCellClick: (String, String) -> Unit,
) {
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val resolved = resolveEntry(schedule, dayKey, entry.id, week, layoutId)
    val slots = resolved?.let { blockSlots(schedule, it, dayKey, week, layoutId) }.orEmpty()
    val isStart = slots.firstOrNull() == entry.id
    val subject = resolved?.let { schedule.subjects[it.subject] }
    val tint = resolved?.let { parseSubjectColor(subject?.color) } ?: Color.Transparent
    val isCurrent = activeSlots.contains(entry.id)
    val foreground = if (isCurrent) contrastingTextColor(tint) else MaterialTheme.colorScheme.onSurface
    val secondary = if (isCurrent) foreground.copy(alpha = 0.78f) else MaterialTheme.colorScheme.onSurfaceVariant
    val title = subject?.shortName?.takeIf { it.isNotBlank() }
        ?: subject?.name
        ?: resolved?.subject
        ?: entry.id
    val location = resolved?.location
    val teacher = subject?.teacher
    val periodTitle = if (resolved != null && isStart) {
        blockTitle(schedule, dayKey, week, resolved)
    } else {
        null
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 1.dp)
            .clipToBounds()
            .clickable {
                onCellClick(dayKey, resolved?.blockStart ?: entry.id)
            },
    ) {
        if (resolved != null && isStart) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(
                        start = 8.dp,
                        end = 2.dp,
                        top = 1.dp,
                        bottom = 1.dp,
                    ),
            ) {
                if (periodTitle != null) {
                    Text(
                        periodTitle,
                        fontSize = if (dense) 8.sp else 9.sp,
                        lineHeight = if (dense) 10.sp else 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = secondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Text(
                    title,
                    fontSize = if (compact || dense) 11.sp else 12.sp,
                    lineHeight = if (compact || dense) 13.sp else 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = foreground,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                if (dense) {
                    val meta = listOfNotNull(
                        location?.takeIf { it.isNotBlank() },
                        teacher?.takeIf { it.isNotBlank() },
                    ).joinToString(" · ")
                    if (meta.isNotBlank()) {
                        Row(verticalAlignment = Alignment.Top) {
                            if (!location.isNullOrBlank()) {
                                LocationPin(color = secondary, size = 8.dp)
                                Spacer(Modifier.width(2.dp))
                            }
                            Text(
                                meta,
                                modifier = Modifier.weight(1f),
                                fontSize = 8.sp,
                                lineHeight = 10.sp,
                                color = secondary,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                } else {
                    if (!location.isNullOrBlank()) {
                        Row(verticalAlignment = Alignment.Top) {
                            LocationPin(
                                color = secondary,
                                size = if (compact) 10.dp else 9.dp,
                            )
                            Spacer(Modifier.width(2.dp))
                            Text(
                                if (compact) compactLocation(location) else location,
                                modifier = Modifier.weight(1f),
                                fontSize = if (compact) 9.sp else 8.sp,
                                lineHeight = if (compact) 11.sp else 10.sp,
                                color = secondary,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    if (!teacher.isNullOrBlank()) {
                        Text(
                            teacher,
                            fontSize = if (compact) 9.sp else 8.sp,
                            lineHeight = if (compact) 11.sp else 10.sp,
                            color = secondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
        if (hint != null) {
            Text(
                hint,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(horizontal = 1.dp, vertical = 1.dp),
                fontSize = if (dense) 7.sp else 8.sp,
                lineHeight = if (dense) 9.sp else 10.sp,
                color = secondary,
                maxLines = 1,
                softWrap = false,
            )
        }
    }
}

/** 合并非默认时间表的连堂块时，整个块只标一次起止时间。 */
private fun blockHint(schedule: Schedule, blockEntries: List<TimeEntry>): String? {
    if (blockEntries.isEmpty()) return null
    val defaults = schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.entries.orEmpty()
    val differs = blockEntries.any { entry ->
        val default = defaults.firstOrNull { it.id == entry.id && it.type == TimeEntry.TYPE_CLASS }
        default == null || default.start != entry.start || default.end != entry.end
    }
    if (!differs) return null
    return "${blockEntries.first().start}–${blockEntries.last().end}"
}

private fun compactLocation(value: String): String =
    Regex("[A-Za-z0-9-]+$").find(value)?.value ?: value

@Composable
private fun LocationPin(color: Color, size: Dp = 10.dp) {
    Canvas(Modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val stroke = 1.2.dp.toPx()
        val pin = Path().apply {
            moveTo(w * 0.5f, h * 0.96f)
            cubicTo(w * 0.08f, h * 0.56f, w * 0.08f, h * 0.06f, w * 0.5f, h * 0.06f)
            cubicTo(w * 0.92f, h * 0.06f, w * 0.92f, h * 0.56f, w * 0.5f, h * 0.96f)
            close()
        }
        drawPath(
            path = pin,
            color = color,
            style = Stroke(width = stroke, cap = StrokeCap.Round, join = StrokeJoin.Round),
        )
        drawCircle(
            color = color,
            radius = w * 0.13f,
            center = Offset(w * 0.5f, h * 0.36f),
        )
    }
}
