package com.houndclasstable.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.TestFactory
import java.io.File
import java.time.OffsetDateTime

/**
 * 跑 shared/fixtures/expected.json 中的全部 case，与 :core 内核逐字段比对。
 * fixture 相对 core module 目录定位：../shared/fixtures。
 */
class ScheduleFixturesTest {

    @Serializable
    private data class ExpectedEntry(
        val slot: String,
        val slotName: String,
        val blockStart: String,
        val span: Int,
        val subject: String,
        val location: String? = null,
    )

    @Serializable
    private data class ExpectedBreak(
        val id: String,
        val name: String,
        val start: String,
        val end: String,
    )

    @Serializable
    private data class Expect(
        val week: Int,
        val current: ExpectedEntry? = null,
        val currentBreak: ExpectedBreak? = null,
        val next: ExpectedEntry? = null,
    )

    @Serializable
    private data class Case(
        val file: String,
        val at: String,
        val layout: String? = null,
        val comment: String? = null,
        val expect: Expect,
    )

    @Serializable
    private data class Cases(val cases: List<Case>)

    // 从测试工作目录向上回溯，定位仓库根下的 shared/fixtures
    private val fixturesDir: File = run {
        var dir = File(System.getProperty("user.dir")).absoluteFile
        while (true) {
            val candidate = File(dir, "shared/fixtures")
            if (File(candidate, "expected.json").isFile) return@run candidate
            dir = dir.parentFile ?: error("无法定位 shared/fixtures（起点: ${System.getProperty("user.dir")}）")
        }
        @Suppress("UNREACHABLE_CODE")
        error("")
    }

    private val scheduleCache = mutableMapOf<String, Schedule>()

    /** 仓库根目录：shared/fixtures 的上两级。 */
    private val repoRoot: File = fixturesDir.parentFile.parentFile

    private fun loadSchedule(file: String): Schedule =
        scheduleCache.getOrPut(file) {
            Schedule.parse(File(fixturesDir, file).readText())
        }

    private fun ClassEntry?.toExpected(): ExpectedEntry? =
        this?.let { ExpectedEntry(it.slot, it.slotName, it.blockStart, it.span, it.subject, it.location) }

    private fun BreakEntry?.toExpected(): ExpectedBreak? =
        this?.let { ExpectedBreak(it.id, it.name, it.start, it.end) }

    private fun fixtureText(file: String): String = File(fixturesDir, file).readText()

    @TestFactory
    fun fixtureCases(): List<DynamicTest> {
        val cases = Json.decodeFromString<Cases>(
            File(fixturesDir, "expected.json").readText()
        ).cases
        assertEquals(31, cases.size, "fixture case 数量")
        return cases.map { case ->
            val label = "${case.file} @ ${case.at}" +
                (case.layout?.let { " [$it]" } ?: "") +
                (case.comment?.let { " — $it" } ?: "")
            DynamicTest.dynamicTest(label) {
                val schedule = loadSchedule(case.file)
                val result = currentAndNext(
                    schedule,
                    OffsetDateTime.parse(case.at),
                    case.layout,
                )
                assertEquals(case.expect.week, result.week, "week")
                assertEquals(case.expect.current, result.current.toExpected(), "current")
                assertEquals(
                    case.expect.currentBreak,
                    result.currentBreak.toExpected(),
                    "currentBreak",
                )
                assertEquals(case.expect.next, result.next.toExpected(), "next")
            }
        }
    }

    @Test
    fun `invalid fixture span across break is rejected`() {
        val error = assertThrows(IllegalArgumentException::class.java) {
            Schedule.parse(fixtureText("invalid-span-across-break.schedule.jsonc"))
        }
        assertTrue(
            error.message.orEmpty().contains("break"),
            "错误信息应指出跨过打断型 break: ${error.message}",
        )
    }

    @Test
    fun `span below one is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replace("\"span\": 2", "\"span\": 0")
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    @Test
    fun `span anchor missing from a layout is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replaceFirst("\"p3\": [", "\"p9\": [")
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    @Test
    fun `span anchor that is a break is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replaceFirst("\"p3\": [", "\"recess\": [")
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    @Test
    fun `span longer than remaining class entries is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replaceFirst("\"p3\": [", "\"p7\": [")
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    // ---- dayLayouts ----

    @Test
    fun `dayLayouts selects layout by weekday and week`() {
        val schedule = loadSchedule("high-school.schedule.jsonc")
        assertEquals("regular", layoutIdFor(schedule, "mon", 8), "第 8 周未命中 9-18")
        assertEquals("winter", layoutIdFor(schedule, "mon", 9), "第 9 周为区间起点")
        assertEquals("winter", layoutIdFor(schedule, "mon", 18), "第 18 周为区间终点")
        assertEquals("regular", layoutIdFor(schedule, "mon", 19), "第 19 周回退默认")
        assertEquals("regular", layoutIdFor(schedule, "tue", 10), "该天未配置")
        assertEquals("regular", layoutIdFor(schedule, "sun", 10), "该天未配置")
    }

    @Test
    fun `dayLayouts takes the first matching rule`() {
        val text = fixtureText("high-school.schedule.jsonc").replace(
            """{ "weeks": "9-18", "layout": "winter" }""",
            """{ "weeks": "1-20", "layout": "regular" }, { "weeks": "9-18", "layout": "winter" }""",
        )
        val schedule = Schedule.parse(text)
        assertEquals("regular", layoutIdFor(schedule, "mon", 10), "第一条命中后不再看后面的规则")
    }

    @Test
    fun `dayLayouts respects week parity`() {
        val text = fixtureText("high-school.schedule.jsonc").replace(
            """{ "weeks": "9-18", "layout": "winter" }""",
            """{ "weeks": "9-18", "weekParity": "odd", "layout": "winter" }""",
        )
        val schedule = Schedule.parse(text)
        assertEquals("winter", layoutIdFor(schedule, "mon", 9), "奇数周命中")
        assertEquals("regular", layoutIdFor(schedule, "mon", 10), "偶数周不命中，回退默认")
    }

    @Test
    fun `explicit layout overrides dayLayouts`() {
        val schedule = loadSchedule("high-school.schedule.jsonc")
        val at = OffsetDateTime.parse("2025-11-03T08:05:00+08:00")
        assertEquals("winter", layoutIdFor(schedule, "mon", 10))
        assertNull(currentAndNext(schedule, at).current, "自动选中 winter，08:05 尚未开始")
        assertEquals("p1", currentAndNext(schedule, at, layoutId = "regular").current?.slot)
    }

    @Test
    fun `dayLayouts with unknown layout is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc").replace(
            """{ "weeks": "9-18", "layout": "winter" }""",
            """{ "weeks": "9-18", "layout": "summer" }""",
        )
        val error = assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
        assertTrue(
            error.message.orEmpty().contains("summer"),
            "错误信息应指出不存在的 layout: ${error.message}",
        )
    }

    @Test
    fun `dayLayouts with invalid weekday key is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replace("\"mon\": [", "\"monday\": [")
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    @Test
    fun `dayLayouts with invalid week parity is rejected`() {
        val text = fixtureText("high-school.schedule.jsonc").replace(
            """{ "weeks": "9-18", "layout": "winter" }""",
            """{ "weeks": "9-18", "weekParity": "weekly", "layout": "winter" }""",
        )
        assertThrows(IllegalArgumentException::class.java) { Schedule.parse(text) }
    }

    @Test
    fun `dayLayouts with invalid weeks is rejected`() {
        for (invalid in listOf("9-", "0", "18-9", "1-2-3", "9-18,")) {
            val text = fixtureText("high-school.schedule.jsonc").replace(
                """{ "weeks": "9-18", "layout": "winter" }""",
                """{ "weeks": "$invalid", "layout": "winter" }""",
            )
            assertThrows(
                IllegalArgumentException::class.java,
                { Schedule.parse(text) },
                "非法 weeks 应被拒绝: $invalid",
            )
        }
    }

    @Test
    fun `unknown fields are ignored`() {
        val text = fixtureText("high-school.schedule.jsonc")
            .replaceFirst("\"formatVersion\": 2,", "\"formatVersion\": 2,\n  \"futureField\": true,")
            .replace(
                """{ "weeks": "9-18", "layout": "winter" }""",
                """{ "weeks": "9-18", "layout": "winter", "futureRuleField": 1 }""",
            )
        val schedule = Schedule.parse(text)
        assertEquals("winter", layoutIdFor(schedule, "mon", 10))
    }

    @Test
    fun `app asset schedule parses`() {
        val asset = File(repoRoot, "android/app/src/main/assets/schedule.jsonc")
        assertTrue(asset.isFile, "找不到 app asset: $asset")
        val schedule = Schedule.parse(asset.readText())
        assertEquals("winter", layoutIdFor(schedule, "mon", 10))
    }
}
