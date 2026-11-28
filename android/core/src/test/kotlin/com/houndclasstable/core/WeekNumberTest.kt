package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.time.LocalDate

/** semesterStart 不必是周一：第 1 周取它所在周的周一。 */
class WeekNumberTest {

    @Test
    fun `monday semester start`() {
        val start = LocalDate.of(2025, 9, 1)
        assertEquals(1, weekNumber(LocalDate.of(2025, 9, 1), start))
        assertEquals(1, weekNumber(LocalDate.of(2025, 9, 7), start))
        assertEquals(2, weekNumber(LocalDate.of(2025, 9, 8), start))
        assertEquals(9, weekNumber(LocalDate.of(2025, 10, 27), start))
    }

    @Test
    fun `tuesday semester start aligns to monday`() {
        val start = LocalDate.of(2026, 9, 1) // 周二；第 1 周周一是 2026-08-31
        assertEquals(1, weekNumber(LocalDate.of(2026, 8, 31), start))
        assertEquals(1, weekNumber(LocalDate.of(2026, 9, 1), start))
        assertEquals(1, weekNumber(LocalDate.of(2026, 9, 6), start))
        assertEquals(2, weekNumber(LocalDate.of(2026, 9, 7), start))
        assertEquals(13, weekNumber(LocalDate.of(2026, 11, 28), start))
        assertEquals(14, weekNumber(LocalDate.of(2026, 11, 30), start))
    }

    @Test
    fun `before week one clamps to one`() {
        val start = LocalDate.of(2026, 9, 1)
        assertEquals(1, weekNumber(LocalDate.of(2026, 8, 30), start))
    }
}
