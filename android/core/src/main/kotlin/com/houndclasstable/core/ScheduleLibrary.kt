package com.houndclasstable.core

import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.Path

/** 多课表库中的一个课表文件。 */
data class ScheduleLibraryEntry(
    /** 课表文件名（在 `schedules/` 内唯一）。 */
    val id: String,
    val path: Path,
    /** 优先取 `meta.name`，解析失败时退回文件名。 */
    val name: String,
    val semesterStart: String?,
)

/**
 * 本地多课表库：所有课表是 `schedules/` 下的独立 JSONC 文件，
 * 每份课表的同步配置放在 `sync/<文件名>`，当前选中项记录在 `active-schedule.txt`。
 */
class ScheduleLibrary(
    val root: Path,
) {
    val schedulesDirectory: Path = root.resolve("schedules")
    val syncDirectory: Path = root.resolve("sync")
    val activeFile: Path = root.resolve("active-schedule.txt")

    /** 列出 `schedules/` 下的全部课表，按文件名排序。 */
    fun entries(): List<ScheduleLibraryEntry> {
        val files = runCatching {
            val stream = Files.list(schedulesDirectory)
            try {
                stream.filter { Files.isRegularFile(it) }.toList()
            } finally {
                stream.close()
            }
        }.getOrDefault(emptyList())
            .filter { path ->
                val fileName = path.fileName.toString()
                !fileName.startsWith(".") && fileName.endsWith(".jsonc", ignoreCase = true)
            }
            .sortedBy { it.fileName.toString().lowercase() }
        return files.map { entry(it) }
    }

    fun entry(id: String): ScheduleLibraryEntry? = entries().firstOrNull { it.id == id }

    /** 当前应加载的课表；记录缺失或已失效时使用列表第一份。 */
    fun activeEntry(): ScheduleLibraryEntry {
        val all = entries()
        if (all.isEmpty()) return entry(schedulesDirectory.resolve("schedule.jsonc"))
        val raw = runCatching {
            if (Files.exists(activeFile)) Files.readString(activeFile, StandardCharsets.UTF_8) else null
        }.getOrNull()
        val id = raw?.trim().orEmpty()
        return all.firstOrNull { it.id == id } ?: all.first()
    }

    fun setActive(id: String) {
        require(entry(id) != null) { "找不到课表：$id" }
        Files.createDirectories(root)
        val temporary = Files.createTempFile(root, ".active-", ".txt")
        try {
            Files.writeString(temporary, "$id\n", StandardCharsets.UTF_8)
            try {
                Files.move(temporary, activeFile,
                    java.nio.file.StandardCopyOption.ATOMIC_MOVE,
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING)
            } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
                Files.move(temporary, activeFile,
                    java.nio.file.StandardCopyOption.REPLACE_EXISTING)
            }
        } finally {
            Files.deleteIfExists(temporary)
        }
    }

    /** 删除课表；若删的是当前课表，把选中记录回退到剩余列表第一份。 */
    fun deleteSchedule(id: String) {
        val entry = entry(id) ?: throw IllegalArgumentException("找不到课表：$id")
        require(entries().size > 1) { "至少保留一份课表" }
        Files.deleteIfExists(entry.path)
        val activeId = runCatching {
            if (Files.exists(activeFile)) Files.readString(activeFile, StandardCharsets.UTF_8).trim() else null
        }.getOrNull()
        if (activeId == id) {
            val first = entries().firstOrNull()
            if (first != null) setActive(first.id) else Files.deleteIfExists(activeFile)
        }
    }

    /** 删除某份课表的同步配置。 */
    fun deleteSyncSettings(schedulePath: Path) {
        runCatching { Files.deleteIfExists(syncSettingsPath(schedulePath)) }
    }

    /** 每份课表独立的同步配置路径：`sync/<课表文件名>`。 */
    fun syncSettingsPath(schedulePath: Path): Path =
        syncDirectory.resolve(schedulePath.fileName.toString())

    /** 把指定课表的文本导出到目标路径。 */
    fun exportSchedule(id: String, destination: Path) {
        val entry = entry(id) ?: throw IllegalArgumentException("找不到课表：$id")
        val text = ScheduleFileStore(entry.path).readText()
            ?: throw IllegalArgumentException("无法读取课表文件")
        ScheduleFileStore(destination).save(text)
    }

    /** 校验并导入一份课表文本；文件名取来源文件名，重名时追加序号。 */
    fun importSchedule(sourceName: String, text: String): ScheduleLibraryEntry {
        Schedule.parse(text)
        Files.createDirectories(schedulesDirectory)
        val fileName = uniqueFileName(sourceName)
        val path = schedulesDirectory.resolve(fileName)
        ScheduleFileStore(path).save(text)
        return entry(path)
    }

    /**
     * 把旧布局（根目录 `schedule.jsonc` + `sync.jsonc`，以及带 `schedules/` 前缀的选中记录）
     * 迁移到统一布局；已迁移时无副作用。
     */
    fun migrateLegacyLayout() {
        val legacySchedule = root.resolve("schedule.jsonc")
        val legacySync = root.resolve("sync.jsonc")
        val legacyActive = runCatching {
            if (Files.exists(activeFile)) Files.readString(activeFile, StandardCharsets.UTF_8) else null
        }.getOrNull()
        val hasLegacySchedule = Files.exists(legacySchedule)
        val hasLegacySync = Files.exists(legacySync)
        if (!hasLegacySchedule && !hasLegacySync && legacyActive == null) return

        Files.createDirectories(schedulesDirectory)
        Files.createDirectories(syncDirectory)

        var migratedName: String? = null
        if (hasLegacySchedule) {
            val text = Files.readString(legacySchedule, StandardCharsets.UTF_8)
            val fileName = availableMigrationName("schedule.jsonc")
            ScheduleFileStore(schedulesDirectory.resolve(fileName)).save(text)
            Files.deleteIfExists(legacySchedule)
            migratedName = fileName
        }

        if (hasLegacySync && migratedName != null) {
            val target = syncDirectory.resolve(migratedName)
            if (!Files.exists(target)) {
                runCatching {
                    Files.move(legacySync, target)
                }.onFailure {
                    ScheduleFileStore(target).save(Files.readString(legacySync, StandardCharsets.UTF_8))
                    Files.deleteIfExists(legacySync)
                }
            } else {
                Files.deleteIfExists(legacySync)
            }
        }

        val trimmedActive = legacyActive?.trim()
        var newActive: String? = null
        if (!trimmedActive.isNullOrEmpty()) {
            newActive = when {
                trimmedActive == "schedule.jsonc" -> migratedName ?: trimmedActive
                trimmedActive.startsWith("schedules/") -> trimmedActive.removePrefix("schedules/")
                trimmedActive.startsWith("sync/") -> trimmedActive.removePrefix("sync/")
                else -> trimmedActive
            }
        } else if (migratedName != null) {
            newActive = migratedName
        }
        if (!newActive.isNullOrEmpty() && Files.exists(schedulesDirectory.resolve(newActive))) {
            Files.writeString(activeFile, "$newActive\n", StandardCharsets.UTF_8)
        }
    }

    private fun availableMigrationName(base: String): String {
        val dot = base.lastIndexOf('.')
        val stem = if (dot > 0) base.substring(0, dot) else base
        var candidate = "$stem.jsonc"
        var index = 2
        while (Files.exists(schedulesDirectory.resolve(candidate)) ||
            Files.exists(syncDirectory.resolve(candidate))) {
            candidate = "$stem $index.jsonc"
            index += 1
        }
        return candidate
    }

    private fun entry(path: Path): ScheduleLibraryEntry {
        val parsed = runCatching {
            if (Files.exists(path)) Schedule.parse(Files.readString(path, StandardCharsets.UTF_8)) else null
        }.getOrNull()
        val metaName = parsed?.meta?.name?.trim().orEmpty()
        val fileName = path.fileName.toString()
        val stem = if (fileName.endsWith(".jsonc", ignoreCase = true)) {
            fileName.dropLast(6)
        } else {
            fileName
        }
        return ScheduleLibraryEntry(
            id = fileName,
            path = path,
            name = metaName.ifEmpty { stem },
            semesterStart = parsed?.meta?.semesterStart,
        )
    }

    private fun uniqueFileName(sourceName: String): String {
        val rawName = sourceName.substringAfterLast('/').substringAfterLast('\\')
        val dot = rawName.lastIndexOf('.')
        var stem = (if (dot > 0) rawName.substring(0, dot) else rawName).trim()
        if (stem.isEmpty()) stem = "导入课表"
        var candidate = "$stem.jsonc"
        var index = 2
        while (Files.exists(schedulesDirectory.resolve(candidate))) {
            candidate = "$stem $index.jsonc"
            index += 1
        }
        return candidate
    }
}
