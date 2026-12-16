package com.houndclasstable.core

/** 原子时间区间（分钟）。 */
data class TimelineInterval(val start: Int, val end: Int)

/** 原子时间段在时间轴上的位置。高度单位为 dp。 */
data class TimelineSegment(
    val start: Int,
    val end: Int,
    val top: Float,
    val height: Float,
) {
    val duration: Int get() = end - start
}

data class TimelinePlacement(val top: Float, val height: Float)

/**
 * 周视图的原子时间轴。
 *
 * [base] 是默认时间表的 class 区间，作为基准行；[others] 是其他作息使用的 class 区间。
 * 基准行按所有区间的边界切分；其他作息中不与基准行重叠的区间（或首尾延伸）成为额外行。
 */
class GridTimeline(
    base: List<TimelineInterval>,
    others: List<TimelineInterval>,
    rowHeight: Float = 76f,
    minimumSegmentHeight: Float = 40f,
) {
    val segments: List<TimelineSegment>
    val totalHeight: Float

    init {
        val baseIntervals = normalize(base)
        val otherIntervals = normalize(others)

        val cuts = mutableSetOf<Int>()
        (baseIntervals + otherIntervals).forEach { interval ->
            cuts += interval.start
            cuts += interval.end
        }
        val cutPoints = cuts.sorted()

        val raw = mutableListOf<TimelineInterval>()
        baseIntervals.forEach { raw += split(it, cutPoints) }

        val extra = mutableListOf<TimelineInterval>()
        otherIntervals.forEach { interval ->
            val overlapping = baseIntervals.filter {
                it.start < interval.end && it.end > interval.start
            }
            if (overlapping.isEmpty()) {
                extra += interval
            } else {
                val firstStart = overlapping.minOf { it.start }
                val lastEnd = overlapping.maxOf { it.end }
                if (interval.start < firstStart) {
                    extra += TimelineInterval(interval.start, firstStart)
                }
                if (interval.end > lastEnd) {
                    extra += TimelineInterval(lastEnd, interval.end)
                }
            }
        }
        merged(extra).forEach { raw += split(it, cutPoints) }

        val unique = raw
            .sortedWith(compareBy<TimelineInterval> { it.start }.thenBy { it.end })
            .distinctBy { it.start to it.end }

        var top = 0f
        val result = mutableListOf<TimelineSegment>()
        unique.forEach { interval ->
            val duration = (interval.end - interval.start).toFloat()
            val height = maxOf(minimumSegmentHeight, duration * rowHeight / 45f)
            result += TimelineSegment(interval.start, interval.end, top, height)
            top += height
        }
        segments = result
        totalHeight = top
    }

    /** 把 class 区间映射到覆盖它的原子行范围；包含中间被压缩的空隙。 */
    fun placement(start: Int, end: Int): TimelinePlacement? {
        if (end <= start) return null
        val overlapping = segments.filter { it.start < end && it.end > start }
        val first = overlapping.minByOrNull { it.top } ?: return null
        val last = overlapping.maxByOrNull { it.top } ?: return null
        return TimelinePlacement(first.top, maxOf(1f, last.top + last.height - first.top))
    }

    private fun normalize(intervals: List<TimelineInterval>): List<TimelineInterval> =
        intervals
            .filter { it.start < it.end }
            .sortedWith(compareBy<TimelineInterval> { it.start }.thenBy { it.end })

    private fun split(interval: TimelineInterval, cuts: List<Int>): List<TimelineInterval> {
        val inside = cuts.filter { it > interval.start && it < interval.end }
        val points = listOf(interval.start) + inside + listOf(interval.end)
        val result = mutableListOf<TimelineInterval>()
        for (index in 0 until points.lastIndex) {
            if (points[index] < points[index + 1]) {
                result += TimelineInterval(points[index], points[index + 1])
            }
        }
        return result
    }

    private fun merged(intervals: List<TimelineInterval>): List<TimelineInterval> {
        val sorted = normalize(intervals)
        val result = mutableListOf<TimelineInterval>()
        sorted.forEach { interval ->
            val last = result.lastOrNull()
            if (last != null && interval.start <= last.end) {
                result[result.lastIndex] = TimelineInterval(last.start, maxOf(last.end, interval.end))
            } else {
                result += interval
            }
        }
        return result
    }
}
