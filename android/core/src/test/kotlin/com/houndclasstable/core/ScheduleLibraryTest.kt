package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.file.Files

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

    @Test
    fun `default schedule is listed and selected by default`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)

        val entries = library.entries()

        assertEquals(1, entries.size)
        assertEquals("schedule.jsonc", entries[0].id)
        assertEquals("默认课表", entries[0].name)
        assertEquals("schedule.jsonc", library.activeEntry().id)
    }

    @Test
    fun `import copies schedule into schedules directory and activates it`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)

        val imported = library.importSchedule("别人的课表.jsonc", scheduleText("别人的课表", "2025-02-24"))
        library.setActive(imported.id)

        assertEquals("schedules/别人的课表.jsonc", imported.id)
        assertEquals("别人的课表", imported.name)
        assertEquals("2025-02-24", imported.semesterStart)
        assertEquals(2, library.entries().size)
        assertEquals(imported.id, library.activeEntry().id)
        assertEquals("schedules/别人的课表.jsonc\n", Files.readString(library.activeFile))

        val duplicate = library.importSchedule("别人的课表.jsonc", scheduleText("另一份"))
        assertEquals("schedules/别人的课表 2.jsonc", duplicate.id)
    }

    @Test
    fun `invalid import is rejected without creating a file`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)

        assertThrows(Exception::class.java) {
            library.importSchedule("坏文件.jsonc", "{ not valid json")
        }
        assertEquals(1, library.entries().size)
        assertFalse(Files.exists(library.libraryDirectory.resolve("坏文件.jsonc")))
    }

    @Test
    fun `stale active id falls back to first entry`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)
        Files.writeString(library.activeFile, "schedules/missing.jsonc\n")

        assertEquals("schedule.jsonc", library.activeEntry().id)
    }

    @Test
    fun `export and delete schedule`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)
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
    fun `sync settings path is per schedule`() {
        val directory = Files.createTempDirectory("hound-library-")
        val primary = defaultSchedulePath(directory)
        ScheduleFileStore(primary).save(scheduleText("默认课表"))
        val library = ScheduleLibrary(primary)
        val imported = library.importSchedule("旧课表.jsonc", scheduleText("旧课表"))

        assertEquals(directory.resolve("sync.jsonc"), library.syncSettingsPath(primary))
        assertEquals(directory.resolve("sync/旧课表.jsonc"), library.syncSettingsPath(imported.path))
    }
}
