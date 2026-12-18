package com.houndclasstable.core

import java.nio.charset.StandardCharsets
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption

/** 读取结果：解析后的课表与原始文本，便于调用方做冲突检测。 */
data class LoadedSchedule(val schedule: Schedule, val text: String)

/**
 * 课表文件读写：UTF-8、父目录自动创建、原子替换。
 * 路径由调用方决定，Android App 使用 `files/schedule.jsonc`。
 */
class ScheduleFileStore(val path: Path) {

    /** 文件不存在时写入示例课表；返回是否发生了创建。 */
    fun ensureExists(sample: String): Boolean {
        if (Files.exists(path)) return false
        save(sample)
        return true
    }

    /** 读取原始文本；文件不存在时返回 null。 */
    fun readText(): String? {
        if (!Files.exists(path)) return null
        return Files.readString(path, StandardCharsets.UTF_8)
    }

    /** 读取并解析；文件不存在时返回 null。 */
    fun load(): LoadedSchedule? {
        val text = readText() ?: return null
        return LoadedSchedule(Schedule.parse(text), text)
    }

    /** 同目录临时文件 + 原子替换；不支持原子移动时退回普通替换。 */
    fun save(text: String) {
        val directory = path.parent ?: Path.of(".")
        Files.createDirectories(directory)
        val temporary = Files.createTempFile(directory, ".schedule-", ".jsonc")
        try {
            Files.writeString(temporary, text, StandardCharsets.UTF_8)
            try {
                Files.move(temporary, path,
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING)
            } catch (_: AtomicMoveNotSupportedException) {
                Files.move(temporary, path, StandardCopyOption.REPLACE_EXISTING)
            }
        } finally {
            Files.deleteIfExists(temporary)
        }
    }
}

/** Android App 的课表库默认课表路径：应用私有目录 `schedules/schedule.jsonc`。 */
fun defaultSchedulePath(filesDirectory: Path): Path =
    filesDirectory.resolve("schedules").resolve("schedule.jsonc")

/** 默认同步配置路径：统一课表库中为 `sync/<课表文件名>`，其他路径沿用同目录 sync.jsonc。 */
fun defaultSyncSettingsPath(schedulePath: Path): Path {
    val parent = schedulePath.parent ?: Path.of(".")
    val fileName = schedulePath.fileName.toString()
    return if (parent.fileName?.toString() == "schedules") {
        (parent.parent ?: parent).resolve("sync").resolve(fileName)
    } else {
        parent.resolve("sync.jsonc")
    }
}
