package com.houndclasstable.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.DynamicTest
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
        val slot: Int,
        val subject: String,
        val location: String? = null,
    )

    @Serializable
    private data class Expect(
        val week: Int,
        val current: ExpectedEntry? = null,
        val next: ExpectedEntry? = null,
    )

    @Serializable
    private data class Case(
        val file: String,
        val at: String,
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
        this?.let { ExpectedEntry(it.slot, it.subject, it.location) }

    @TestFactory
    fun fixtureCases(): List<DynamicTest> {
        val cases = Json.decodeFromString<Cases>(
            File(fixturesDir, "expected.json").readText()
        ).cases
        return cases.map { case ->
            val label = "${case.file} @ ${case.at}" +
                (case.comment?.let { " — $it" } ?: "")
            DynamicTest.dynamicTest(label) {
                val schedule = loadSchedule(case.file)
                val result = currentAndNext(schedule, OffsetDateTime.parse(case.at))
                assertEquals(case.expect.week, result.week, "week")
                assertEquals(case.expect.current, result.current.toExpected(), "current")
                assertEquals(case.expect.next, result.next.toExpected(), "next")
            }
        }
    }
}
