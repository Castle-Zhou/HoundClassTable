package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.nio.file.Path

class ScheduleLibraryTest {

    private fun scheduleText(name: String, semesterStart: String = "2026-09-01"): String = """
        {
          "formatVersion": 2,
          "meta": { "name": "$name", "semesterStart": "$semesterStart", "defaultTimeLayout": "regular" },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" }
              ]
            }
          },
          "subjects": { "math": { "name": "数学", "color": "#2980B9" } },
          "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "math" } ] } }
        }
    """.trimIndent()

    private fun writeSchedule(library: ScheduleLibrary, fileName: String, text: String) {
        Files.createDirectories(library.schedulesDirectory)
        ScheduleFileStore(library.schedulesDirectory.resolve(fileName)).save(text)
    }

    @Test
    fun `entries list schedules and first is fallback active`() {
        val library = ScheduleLibrary(Files.createTempDirectory("hound-library-"))
        writeSchedule(library, "b.jsonc", scheduleText("课表 B"))
        writeSchedule(library, "a.jsonc", scheduleText("课表 A"))

        val entries = library.entries()

        assertEquals(listOf("a.jsonc", "b.jsonc"), entries.map { it.id })
        assertEquals("课表 A", entries[0].name)
        assertEquals("a.jsonc", library.activeEntry().id)
    }

    @Test
    fun `import copies schedule into schedules directory and activates it`() {
        val library = ScheduleLibrary(Files.createTempDirectory("hound-library-"))
        writeSchedule(library, "schedule.jsonc", scheduleText("默认课表"))
        library.setActive("schedule.jsonc")

        val imported = library.importSchedule("别人的课表.jsonc", scheduleText("别人的课表", "2025-02-24"))
        library.setActive(imported.id)

        assertEquals("别人的课表.jsonc", imported.id)
        assertEquals("别人的课表", imported.name)
        assertEquals("2025-02-24", imported.semesterStart)
        assertEquals(2, library.entries().size)
        assertEquals(imported.id, library.activeEntry().id)
        assertEquals("别人的课表.jsonc\n", Files.readString(library.activeFile))

        val duplicate = library.importSchedule("别人的课表.jsonc", scheduleText("另一份"))
        assertEquals("别人的课表 2.jsonc", duplicate.id)
    }

    @Test
    fun `invalid import is rejected without creating a file`() {
        val library = ScheduleLibrary(Files.createTempDirectory("hound-library-"))
        writeSchedule(library, "schedule.jsonc", scheduleText("默认课表"))

        assertThrows(Exception::class.java) {
            library.importSchedule("坏文件.jsonc", "{ not valid json")
        }
        assertEquals(1, library.entries().size)
        assertFalse(Files.exists(library.schedulesDirectory.resolve("坏文件.jsonc")))
    }

    @Test
    fun `stale active id falls back to first entry`() {
        val library = ScheduleLibrary(Files.createTempDirectory("hound-library-"))
        writeSchedule(library, "schedule.jsonc", scheduleText("默认课表"))
        Files.writeString(library.activeFile, "missing.jsonc\n")

        assertEquals("schedule.jsonc", library.activeEntry().id)
    }

    @Test
    fun `export and delete schedule`() {
        val directory = Files.createTempDirectory("hound-library-")
        val library = ScheduleLibrary(directory)
        writeSchedule(library, "schedule.jsonc", scheduleText("默认课表"))
        val imported = library.importSchedule("旧课表.jsonc", scheduleText("旧课表"))
        library.setActive(imported.id)

        val exported = directory.resolve("导出.jsonc")
        library.exportSchedule(imported.id, exported)
        assertEquals(scheduleText("旧课表"), Files.readString(exported))

        library.deleteSchedule(imported.id)
        assertEquals(1, library.entries().size)
        assertEquals("schedule.jsonc", library.activeEntry().id)
        assertThrows(IllegalArgumentException::class.java) {
            library.deleteSchedule("schedule.jsonc")
        }
    }

    @Test
    fun `sync settings path is per schedule file`() {
        val directory = Files.createTempDirectory("hound-library-")
        val library = ScheduleLibrary(directory)
        val schedulePath = library.schedulesDirectory.resolve("旧课表.jsonc")

        assertEquals(directory.resolve("sync").resolve("旧课表.jsonc"),
            library.syncSettingsPath(schedulePath))
        assertEquals("/HoundClassTable/旧课表.jsonc", defaultRemotePath(schedulePath))
    }

    @Test
    fun `legacy layout migration preserves files and active schedule`() {
        val root = Files.createTempDirectory("hound-library-")
        Files.createDirectories(root.resolve("schedules"))
        Files.createDirectories(root.resolve("sync"))
        Files.writeString(root.resolve("schedule.jsonc"), scheduleText("主课表"))
        Files.writeString(root.resolve("sync.jsonc"),
            """{"server":"https://example.com","username":"u","remotePath":"/HoundClassTable/schedule.jsonc"}""")
        Files.writeString(root.resolve("schedules/旧课表.jsonc"), scheduleText("旧课表"))
        Files.writeString(root.resolve("active-schedule.txt"), "schedules/旧课表.jsonc\n")

        val library = ScheduleLibrary(root)
        library.migrateLegacyLayout()

        assertFalse(Files.exists(root.resolve("schedule.jsonc")))
        assertFalse(Files.exists(root.resolve("sync.jsonc")))
        assertTrue(Files.exists(library.schedulesDirectory.resolve("schedule.jsonc")))
        assertTrue(Files.exists(library.syncDirectory.resolve("schedule.jsonc")))
        assertEquals("旧课表.jsonc\n", Files.readString(library.activeFile))
        assertEquals("旧课表.jsonc", library.activeEntry().id)
        assertEquals(setOf("schedule.jsonc", "旧课表.jsonc"), library.entries().map { it.id }.toSet())

        library.migrateLegacyLayout()
        assertEquals(2, library.entries().size)
    }
}
