package com.houndclasstable.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * 当前课程块的分段进度条；连堂按每节独立分段显示。
 * 段宽按每节时长比例分配，但会限制单段占比，避免长连堂把短节压得看不见。
 */
@Composable
fun CourseProgressBar(
    block: TodayBlock,
    nowMinutes: Int,
    tint: Color,
    modifier: Modifier = Modifier,
    height: Dp = 8.dp,
) {
    val segments = block.segments.ifEmpty {
        listOf(TodayBlockSegment(block.id, block.startMinutes, block.endMinutes))
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
    ) {
        val spacing = if (segments.size > 1) 3.dp else 0.dp
        val spacingTotal = spacing * (segments.size - 1).coerceAtLeast(0)
        val available = (maxWidth - spacingTotal).coerceAtLeast(0.dp)
        val widths = segmentWidths(segments, available.value)
        Row(
            modifier = Modifier.fillMaxSize(),
            horizontalArrangement = Arrangement.spacedBy(spacing),
        ) {
            segments.forEachIndexed { index, segment ->
                Box(
                    modifier = Modifier
                        .width(widths[index].dp)
                        .fillMaxHeight()
                        .clip(CircleShape)
                        .background(tint.copy(alpha = 0.18f)),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(segmentProgress(segment, nowMinutes))
                            .clip(CircleShape)
                            .background(tint),
                    )
                }
            }
        }
    }
}

/** 先按分钟数比例分配；明显过短的段提升到最小占比，剩余宽度再按比例分给其他段。 */
private fun segmentWidths(segments: List<TodayBlockSegment>, availableWidth: Float): List<Float> {
    val count = segments.size
    if (count == 0) return emptyList()
    if (count == 1) return listOf(availableWidth)

    val durations = segments.map {
        (it.endMinutes - it.startMinutes).coerceAtLeast(1).toFloat()
    }
    val minShare = minOf(0.20f, 0.5f / count)
    val minWidth = availableWidth * minShare

    val widths = MutableList(count) { 0f }
    val free = (0 until count).toMutableSet()
    var remainingWidth = availableWidth
    var remainingDuration = durations.sum()

    while (free.isNotEmpty()) {
        val proposed = free.map { index ->
            index to remainingWidth * durations[index] / remainingDuration
        }
        val tooSmall = proposed.filter { it.second < minWidth }
        if (tooSmall.isEmpty()) {
            proposed.forEach { (index, width) -> widths[index] = width }
            break
        }
        tooSmall.forEach { (index, _) ->
            widths[index] = minWidth
            remainingWidth -= minWidth
            remainingDuration -= durations[index]
            free.remove(index)
        }
    }
    return widths
}

private fun segmentProgress(segment: TodayBlockSegment, nowMinutes: Int): Float {
    if (nowMinutes >= segment.endMinutes) return 1f
    if (nowMinutes <= segment.startMinutes) return 0f
    val duration = (segment.endMinutes - segment.startMinutes).coerceAtLeast(1)
    return (nowMinutes - segment.startMinutes).toFloat() / duration
}
