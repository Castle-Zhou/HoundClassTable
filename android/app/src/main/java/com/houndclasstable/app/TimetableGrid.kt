package com.houndclasstable.app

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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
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
import com.houndclasstable.core.Evaluation
import com.houndclasstable.core.Schedule
import com.houndclasstable.core.TimeEntry
import com.houndclasstable.core.blockSlots
import com.houndclasstable.core.classEntries
import com.houndclasstable.core.dayLayout
import com.houndclasstable.core.layoutIdFor
import com.houndclasstable.core.resolveEntry

private val TimeColumnWidth: Dp = 50.dp
private val MinDayColumnWidth: Dp = 40.dp
private val HeaderHeight: Dp = 64.dp
private val DenseHeaderHeight: Dp = 56.dp
private val WideRowHeight: Dp = 82.dp
private val CompactRowHeight: Dp = 76.dp
private val DenseRowHeight: Dp = 64.dp

private data class GridRow(
    val id: String,
    val name: String,
    val start: String,
    val end: String,
)

private fun gridRows(schedule: Schedule, week: Int): List<GridRow> {
    val rows = mutableListOf<GridRow>()
    val seen = mutableSetOf<String>()

    val defaultEntries = schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.entries.orEmpty()
    for (entry in defaultEntries) {
        if (entry.type != TimeEntry.TYPE_CLASS) continue
        if (!seen.add(entry.id)) continue
        rows += GridRow(entry.id, entry.name, entry.start, entry.end)
    }

    for (dayKey in DAY_KEYS) {
        val layout = dayLayout(schedule, dayKey, week) ?: continue
        for (entry in classEntries(layout)) {
            if (!seen.add(entry.id)) continue
            rows += GridRow(entry.id, entry.name, entry.start, entry.end)
        }
    }
    return rows
}

/** 星期 × 节次的可滚动课表网格；列宽按可用宽度自适应，手机上也能一次看到七天。 */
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
    val rows = remember(schedule, week) { gridRows(schedule, week) }
    val vertical = rememberScrollState()
    val dividerColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f)

    BoxWithConstraints(modifier = modifier) {
        // 预留时间列后把剩余宽度均分给 7 天；极窄屏才允许轻微横向滚动。
        val available = maxWidth - TimeColumnWidth
        val rawDayWidth = available / 7f
        val dayWidth = if (rawDayWidth < MinDayColumnWidth) MinDayColumnWidth else rawDayWidth
        val compact = dayWidth < 72.dp
        val rowHeight = when {
            dense -> DenseRowHeight
            compact -> CompactRowHeight
            else -> WideRowHeight
        }
        val headerHeight = if (dense) DenseHeaderHeight else HeaderHeight

        Surface(
            modifier = Modifier.fillMaxSize(),
            shape = RoundedCornerShape(12.dp),
            color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.22f),
        ) {
            Column(
                modifier = Modifier.verticalScroll(vertical),
            ) {
                Row(Modifier.height(headerHeight)) {
                    Box(
                        Modifier
                            .width(TimeColumnWidth)
                            .fillMaxHeight()
                            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.45f)),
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
                            onClick = { onHeaderClick(dayKey) },
                        )
                    }
                }
                Box(
                    Modifier
                        .fillMaxWidth()
                        .height(0.5.dp)
                        .background(dividerColor),
                )

                rows.forEach { row ->
                    Row(Modifier.height(rowHeight)) {
                        TimeCell(row, dividerColor)
                        DAY_KEYS.forEach { dayKey ->
                            DayCell(
                                schedule = schedule,
                                dayKey = dayKey,
                                week = week,
                                todayKey = todayKey,
                                evaluation = evaluation,
                                row = row,
                                width = dayWidth,
                                compact = compact,
                                dense = dense,
                                dividerColor = dividerColor,
                                onClick = onCellClick,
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
    onClick: () -> Unit,
) {
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val layoutName = schedule.timeLayouts[layoutId]?.name
    val isDefault = layoutId == schedule.meta.defaultTimeLayout
    val isToday = week == currentWeek && dayKey == todayKey
    val index = DAY_KEYS.indexOf(dayKey)

    Column(
        modifier = Modifier
            .width(width)
            .fillMaxHeight()
            .background(
                if (isToday) {
                    MaterialTheme.colorScheme.primary.copy(alpha = 0.10f)
                } else {
                    MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)
                }
            )
            .clickable(onClick = onClick)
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

@Composable
private fun TimeCell(row: GridRow, dividerColor: Color) {
    Box(
        Modifier
            .width(TimeColumnWidth)
            .fillMaxHeight()
            .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)),
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 2.dp, vertical = 4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Text(row.name, fontSize = 10.sp, lineHeight = 12.sp, fontWeight = FontWeight.Bold, maxLines = 1)
            Text(row.start, fontSize = 9.sp, lineHeight = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(row.end, fontSize = 9.sp, lineHeight = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Box(
            Modifier
                .align(Alignment.BottomCenter)
                .fillMaxWidth()
                .height(0.5.dp)
                .background(dividerColor),
        )
    }
}

@Composable
private fun DayCell(
    schedule: Schedule,
    dayKey: String,
    week: Int,
    todayKey: String,
    evaluation: Evaluation?,
    row: GridRow,
    width: Dp,
    compact: Boolean,
    dense: Boolean,
    dividerColor: Color,
    onClick: (String, String) -> Unit,
) {
    val layoutId = layoutIdFor(schedule, dayKey, week)
    val layout = schedule.timeLayouts[layoutId]
    val entry = layout?.entries?.firstOrNull {
        it.id == row.id && it.type == TimeEntry.TYPE_CLASS
    }
    val resolved = if (entry != null) {
        resolveEntry(schedule, dayKey, row.id, week, layoutId)
    } else {
        null
    }
    val slots = resolved?.let { blockSlots(schedule, it, dayKey, week, layoutId) }.orEmpty()
    val isStart = slots.firstOrNull() == row.id
    val isEnd = slots.lastOrNull() == row.id
    val continues = resolved != null && !isEnd
    val currentLesson = evaluation
        ?.takeIf { it.week == week && dayKey == todayKey }
        ?.current
    val isCurrent = resolved != null &&
        currentLesson != null &&
        blockSlots(schedule, currentLesson, dayKey, week, layoutId).contains(row.id)

    val darkTheme = isSystemInDarkTheme()
    val tint = resolved?.let { parseSubjectColor(schedule.subjects[it.subject]?.color) }
        ?: Color.Transparent
    val subject = resolved?.let { schedule.subjects[it.subject] }
    val location = resolved?.location
    val teacher = subject?.teacher
    // 网格里优先用简称，和菜单栏一致；没有简称时回退到全称。
    val title = subject?.shortName?.takeIf { it.isNotBlank() }
        ?: subject?.name
        ?: resolved?.subject
        ?: row.id

    val shape = RoundedCornerShape(
        topStart = if (isStart) 8.dp else 0.dp,
        topEnd = if (isStart) 8.dp else 0.dp,
        bottomStart = if (isEnd) 8.dp else 0.dp,
        bottomEnd = if (isEnd) 8.dp else 0.dp,
    )
    val background = when {
        resolved == null -> MaterialTheme.colorScheme.surface.copy(alpha = 0.42f)
        isCurrent -> tint
        else -> tint.copy(alpha = if (darkTheme) 0.24f else 0.16f)
    }
    val foreground = if (isCurrent) contrastingTextColor(tint)
    else MaterialTheme.colorScheme.onSurface
    val secondary = if (isCurrent) foreground.copy(alpha = 0.78f)
    else MaterialTheme.colorScheme.onSurfaceVariant

    val hint = if (!compact && entry != null &&
        (entry.start != row.start || entry.end != row.end)
    ) {
        "${entry.start}–${entry.end}"
    } else {
        null
    }

    Box(
        modifier = Modifier
            .width(width)
            .fillMaxHeight()
            .padding(horizontal = 1.dp)
            .clip(shape)
            .background(background)
            .clickable { onClick(dayKey, resolved?.blockStart ?: row.id) },
    ) {
        if (resolved != null) {
            Row(Modifier.fillMaxSize()) {
                if (!isCurrent) {
                    Spacer(
                        Modifier
                            .width(if (compact) 3.dp else 4.dp)
                            .fillMaxHeight()
                            .background(tint),
                    )
                }
                if (isStart) {
                    Column(
                        Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .padding(
                                start = if (compact || dense) 4.dp else 8.dp,
                                end = 2.dp,
                                top = 1.dp,
                                bottom = 1.dp,
                            ),
                    ) {
                        Text(
                            title,
                            fontSize = 12.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            color = foreground,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (dense) {
                            // 短屏横屏把地点和教师压成一行，给课程名留出更多高度。
                            val meta = listOfNotNull(
                                location?.takeIf { it.isNotBlank() },
                                teacher?.takeIf { it.isNotBlank() },
                            ).joinToString(" · ")
                            if (meta.isNotBlank()) {
                                Row(verticalAlignment = Alignment.Top) {
                                    if (!location.isNullOrBlank()) {
                                        LocationPin(color = secondary, size = 9.dp)
                                        Spacer(Modifier.width(2.dp))
                                    }
                                    Text(
                                        meta,
                                        modifier = Modifier.weight(1f),
                                        fontSize = 9.sp,
                                        lineHeight = 11.sp,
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
                                        fontSize = if (compact) 10.sp else 9.sp,
                                        lineHeight = if (compact) 12.sp else 11.sp,
                                        color = secondary,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            }
                            if (!teacher.isNullOrBlank()) {
                                Text(
                                    teacher,
                                    fontSize = if (compact) 10.sp else 9.sp,
                                    lineHeight = if (compact) 12.sp else 11.sp,
                                    color = secondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
            }
        }
        if (!continues) {
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .height(0.5.dp)
                    .background(dividerColor),
            )
        }
        if (hint != null && !isStart) {
            Text(
                hint,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(3.dp),
                fontSize = 8.sp,
                lineHeight = 10.sp,
                color = secondary,
            )
        }
    }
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
