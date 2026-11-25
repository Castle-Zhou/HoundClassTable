package com.houndclasstable.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Assertions.assertEquals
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
        assertEquals(29, cases.size, "fixture case 数量")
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
}
