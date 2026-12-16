package com.houndclasstable.core

import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.nio.file.Path

/** 多课表库中的一个课表文件。 */
data class ScheduleLibraryEntry(
    /** 相对库根目录的路径：默认文件为文件名，其余为 `schedules/<文件名>`。 */
    val id: String,
    val path: Path,
    /** 优先取 `meta.name`，解析失败时退回文件名。 */
    val name: String,
    val semesterStart: String?,
)

/**
 * 本地多课表库：默认课表保持在原路径，其余课表放在同目录 `schedules/` 下。
 * 当前选中的课表 id 记录在 `active-schedule.txt`，缺失或失效时使用列表第一份。
 */
class ScheduleLibrary(
    val defaultPath: Path,
) {
    val root: Path = defaultPath.toAbsolutePath().parent ?: Path.of(".")
    val libraryDirectory: Path = root.resolve("schedules")
    val syncDirectory: Path = root.resolve("sync")
    val activeFile: Path = root.resolve("active-schedule.txt")
    val defaultId: String get() = defaultPath.fileName.toString()

    /** 列出本地实际存在的课表：默认文件排第一，其余按文件名排序。 */
    fun entries(): List<ScheduleLibraryEntry> {
        val result = mutableListOf<ScheduleLibraryEntry>()
        if (Files.exists(defaultPath)) {
            result += entry(defaultPath, defaultId, "课表")
        }
        val files = runCatching {
            val stream = Files.list(libraryDirectory)
            try {
                stream.filter { Files.isRegularFile(it) }.toList()
            } finally {
                stream.close()
            }
        }.getOrDefault(emptyList())
            .sortedBy { it.fileName.toString().lowercase() }
        for (path in files) {
            val fileName = path.fileName.toString()
            if (fileName.startsWith(".")) continue
            if (!fileName.endsWith(".jsonc", ignoreCase = true)) continue
            result += entry(path, "schedules/$fileName", path.fileName.toString().removeSuffix(".jsonc"))
        }
        return result
    }

    fun entry(id: String): ScheduleLibraryEntry? = entries().firstOrNull { it.id == id }

    /** 当前应加载的课表；记录缺失或已失效时使用列表第一份。 */
    fun activeEntry(): ScheduleLibraryEntry {
        val all = entries()
        if (all.isEmpty()) return entry(defaultPath, defaultId, "课表")
        val raw = runCatching {
            if (Files.exists(activeFile)) Files.readString(activeFile, StandardCharsets.UTF_8) else null
        }.getOrNull()
        val id = raw?.trim().orEmpty()
        if (id.isNotEmpty()) all.firstOrNull { it.id == id }?.let { return it }
        return all.first()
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

    /** 每份课表独立的同步配置路径；默认文件沿用旧的位置 `sync.jsonc`。 */
    fun syncSettingsPath(schedulePath: Path): Path {
        val normalized = schedulePath.toAbsolutePath().normalize()
        val defaultNorm = defaultPath.toAbsolutePath().normalize()
        if (normalized == defaultNorm) return root.resolve("sync.jsonc")
        val fileName = normalized.fileName.toString()
        val dot = fileName.lastIndexOf('.')
        val stem = if (dot > 0) fileName.substring(0, dot) else fileName
        return syncDirectory.resolve("$stem.jsonc")
    }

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
        Files.createDirectories(libraryDirectory)
        val fileName = uniqueFileName(sourceName)
        val path = libraryDirectory.resolve(fileName)
        ScheduleFileStore(path).save(text)
        return entry(path, "schedules/$fileName", path.fileName.toString().removeSuffix(".jsonc"))
    }

    private fun entry(path: Path, id: String, fallbackName: String): ScheduleLibraryEntry {
        val parsed = runCatching {
            if (Files.exists(path)) Schedule.parse(Files.readString(path, StandardCharsets.UTF_8)) else null
        }.getOrNull()
        val metaName = parsed?.meta?.name?.trim().orEmpty()
        return ScheduleLibraryEntry(
            id = id,
            path = path,
            name = metaName.ifEmpty { fallbackName },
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
        while (Files.exists(libraryDirectory.resolve(candidate))) {
            candidate = "$stem $index.jsonc"
            index += 1
        }
        return candidate
    }
}
