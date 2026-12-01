package com.houndclasstable.app

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import java.time.LocalDate
import java.time.format.DateTimeFormatter

val DAY_KEYS = listOf("mon", "tue", "wed", "thu", "fri", "sat", "sun")

fun weekdayLabel(dayKey: String): String = when (dayKey) {
    "mon" -> "周一"
    "tue" -> "周二"
    "wed" -> "周三"
    "thu" -> "周四"
    "fri" -> "周五"
    "sat" -> "周六"
    else -> "周日"
}

private val dateFormatter = DateTimeFormatter.ofPattern("M/d")

/** 指定周、指定星期索引（周一 = 0）的日期标签。 */
fun dateLabel(semesterStart: String, week: Int, dayIndex: Int): String {
    return runCatching {
        val start = LocalDate.parse(semesterStart)
        val weekOneMonday = start.minusDays((start.dayOfWeek.value - 1).toLong())
        val date = weekOneMonday.plusDays((week - 1L) * 7L + dayIndex)
        date.format(dateFormatter)
    }.getOrDefault("")
}

fun parseSubjectColor(hex: String?): Color {
    if (hex.isNullOrBlank()) return Color(0xFF8E8E93)
    return runCatching { Color(android.graphics.Color.parseColor(hex)) }
        .getOrDefault(Color(0xFF8E8E93))
}

fun contrastingTextColor(background: Color): Color =
    if (background.luminance() > 0.6f) Color.Black else Color.White
