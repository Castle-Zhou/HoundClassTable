package com.houndclasstable.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** 当前课程块的分段进度条；连堂按每节独立分段显示。 */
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
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(height),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        segments.forEach { segment ->
            val weight = (segment.endMinutes - segment.startMinutes).coerceAtLeast(1)
            Box(
                modifier = Modifier
                    .weight(weight.toFloat())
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

private fun segmentProgress(segment: TodayBlockSegment, nowMinutes: Int): Float {
    if (nowMinutes >= segment.endMinutes) return 1f
    if (nowMinutes <= segment.startMinutes) return 0f
    val duration = (segment.endMinutes - segment.startMinutes).coerceAtLeast(1)
    return (nowMinutes - segment.startMinutes).toFloat() / duration
}
