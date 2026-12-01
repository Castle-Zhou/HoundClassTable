package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ScheduleEditorTest {

    private fun sample(): Schedule = Schedule(
        formatVersion = 2,
        meta = Meta("测试课表", "2026-09-01", "regular"),
        timeLayouts = mapOf(
            "regular" to TimeLayout(
                "常规作息",
                listOf(
                    TimeEntry("p1", "第1节", "class", "08:00", "08:45"),
                    TimeEntry("p2", "第2节", "class", "08:55", "09:40"),
                    TimeEntry("big", "大课间", "break", "09:40", "09:50"),
                    TimeEntry("p3", "第3节", "class", "09:50", "10:35"),
                ),
            ),
            "winter" to TimeLayout(
                "冬季作息",
                listOf(
                    TimeEntry("p1", "第1节", "class", "08:10", "08:55"),
                    TimeEntry("p2", "第2节", "class", "09:05", "09:50"),
                    TimeEntry("big", "大课间", "break", "09:50", "10:00"),
                    TimeEntry("p3", "第3节", "class", "10:00", "10:45"),
                ),
            ),
        ),
        subjects = mapOf(
            "math" to Subject("数学", color = "#2980B9"),
            "physics" to Subject("物理", color = "#8E44AD"),
        ),
        grid = mapOf(
            "mon" to mapOf(
                "p1" to listOf(Rule("1-20", subject = "math")),
            ),
        ),
    )

    @Test
    fun `set rules adds and removes cells`() {
        val editor = ScheduleEditor(sample())

        editor.setRules("mon", "p2", listOf(Rule("5", subject = "physics")))
        assertEquals(listOf(Rule("5", subject = "physics")),
            editor.schedule.grid["mon"]?.get("p2"))

        editor.setRules("mon", "p2", emptyList())
        assertNull(editor.schedule.grid["mon"]?.get("p2"))

        editor.setRules("mon", "p1", emptyList())
        assertNull(editor.schedule.grid["mon"])
    }

    @Test
    fun `delete subject rejects referenced subject`() {
        val editor = ScheduleEditor(sample())
        val error = assertThrows(IllegalArgumentException::class.java) {
            editor.deleteSubject("math")
        }
        assertTrue(error.message!!.contains("引用"))
        assertEquals(sample().subjects, editor.schedule.subjects)

        editor.deleteSubject("physics")
        assertNull(editor.schedule.subjects["physics"])
    }

    @Test
    fun `upsert and day layout`() {
        val editor = ScheduleEditor(sample())
        editor.upsertSubject("english", Subject("英语", color = "#27AE60"))
        assertEquals("英语", editor.schedule.subjects["english"]?.name)

        editor.replaceDayLayouts("mon", listOf(DayLayoutRule("9-18", layout = "winter")))
        assertEquals("winter", layoutIdFor(editor.schedule, "mon", 10))
        assertEquals("regular", layoutIdFor(editor.schedule, "mon", 8))

        editor.replaceDayLayouts("mon", emptyList())
        assertEquals("regular", layoutIdFor(editor.schedule, "mon", 10))
    }

    @Test
    fun `resolve span and max span`() {
        var schedule = sample()
        schedule = schedule.copy(
            grid = mapOf(
                "mon" to mapOf(
                    "p1" to listOf(Rule("1-20", subject = "math", span = 2)),
                ),
            ),
        )

        val entry = resolveEntry(schedule, "mon", "p2", 5)
        assertEquals("p1", entry?.blockStart)
        assertEquals(2, entry?.span)
        assertEquals(listOf("p1", "p2"),
            blockSlots(schedule, entry!!, "mon", 5))

        assertEquals(2, maxSpan(schedule, "regular", "p1"))
        assertEquals(1, maxSpan(schedule, "regular", "p2"))
        assertNull(resolveEntry(schedule, "mon", "p3", 5))
    }

    @Test
    fun `replace time layouts validates default`() {
        val editor = ScheduleEditor(sample())
        editor.replaceTimeLayouts(editor.schedule.timeLayouts, "winter")
        assertEquals("winter", editor.schedule.meta.defaultTimeLayout)

        assertThrows(IllegalArgumentException::class.java) {
            editor.replaceTimeLayouts(editor.schedule.timeLayouts, "missing")
        }
        assertEquals("winter", editor.schedule.meta.defaultTimeLayout)
    }
}
