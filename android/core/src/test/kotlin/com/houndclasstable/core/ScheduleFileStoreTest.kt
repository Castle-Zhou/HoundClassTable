package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.nio.file.Files

class ScheduleFileStoreTest {

    private val sample = """
        {
          "formatVersion": 2,
          "meta": { "name": "示例", "semesterStart": "2026-09-01", "defaultTimeLayout": "regular" },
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
    fun `ensureExists creates parent directory and sample once`() {
        val directory = Files.createTempDirectory("hound-store-")
        val path = defaultSchedulePath(directory.resolve("nested/files"))
        val store = ScheduleFileStore(path)

        assertTrue(store.ensureExists(sample))
        assertTrue(Files.exists(path))
        assertFalse(store.ensureExists(sample))
        assertEquals(sample, store.readText())
    }

    @Test
    fun `save and load round trip`() {
        val path = Files.createTempDirectory("hound-store-").resolve("schedule.jsonc")
        val store = ScheduleFileStore(path)

        store.save(sample)
        val loaded = store.load()

        assertNotNull(loaded)
        assertEquals("示例", loaded!!.schedule.meta.name)
        assertEquals(sample, loaded.text)
        assertEquals("示例", loaded.schedule.meta.name)
    }

    @Test
    fun `save replaces existing file`() {
        val path = Files.createTempDirectory("hound-store-").resolve("schedule.jsonc")
        val store = ScheduleFileStore(path)
        store.save("old")
        store.save("新内容")

        assertEquals("新内容", store.readText())
    }

    @Test
    fun `missing file returns null`() {
        val store = ScheduleFileStore(
            Files.createTempDirectory("hound-store-").resolve("missing.jsonc")
        )
        assertNull(store.readText())
        assertNull(store.load())
    }

    @Test
    fun `default library paths use schedules and sync directories`() {
        val files = Files.createTempDirectory("hound-store-")
        val schedule = defaultSchedulePath(files)
        assertEquals(files.resolve("schedules").resolve("schedule.jsonc"), schedule)
        assertEquals(files.resolve("sync").resolve("schedule.jsonc"),
            defaultSyncSettingsPath(schedule))
    }
}
