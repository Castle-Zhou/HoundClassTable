package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File

class ScheduleSerializerTest {

    // 从测试工作目录向上回溯，定位仓库根下的 shared/fixtures。
    private val fixturesDir: File = findFixturesDir()

    private fun findFixturesDir(): File {
        var dir = File(System.getProperty("user.dir")).absoluteFile
        while (true) {
            val candidate = File(dir, "shared/fixtures")
            if (File(candidate, "expected.json").isFile) return candidate
            dir = dir.parentFile ?: error("无法定位 shared/fixtures")
        }
    }

    @Test
    fun `fixture round trip keeps schedule`() {
        for (file in listOf("high-school.schedule.jsonc", "university.schedule.jsonc")) {
            val original = Schedule.parse(File(fixturesDir, file).readText())
            val written = serializeSchedule(original)
            assertTrue(written.startsWith("// HoundClassTable 课表"))
            // 空规则格子会被规范化掉；用再次序列化验证内容稳定。
            assertEquals(written, serializeSchedule(Schedule.parse(written)), file)
        }
    }

    @Test
    fun `defaults and nulls are omitted`() {
        val schedule = Schedule.parse(File(fixturesDir, "high-school.schedule.jsonc").readText())
        val text = serializeSchedule(schedule)
        assertFalse(text.contains("\"span\": 1"))
        assertFalse(text.contains("\"interruptsSpan\": true"))
        assertFalse(text.contains("\"shortName\": null"))
        assertFalse(text.contains("null,"))
    }
}
