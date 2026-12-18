import Foundation

/// 多课表库中的一个课表文件。
public struct ScheduleLibraryEntry: Identifiable, Equatable, Sendable {
    /// 课表文件名（在 `schedules/` 内唯一）。
    public let id: String
    public let url: URL
    /// 优先取 `meta.name`，解析失败时退回文件名。
    public let name: String
    public let semesterStart: String?
}

public enum ScheduleLibraryError: Error, Equatable, LocalizedError {
    case invalidSchedule(String)
    case scheduleNotFound(id: String)
    case invalidUTF8(url: URL)
    case cannotDeleteLastSchedule

    public var errorDescription: String? {
        switch self {
        case .invalidSchedule(let message):
            return "无法导入课表：\(message)"
        case .scheduleNotFound(let id):
            return "找不到课表：\(id)"
        case .invalidUTF8(let url):
            return "课表文件不是有效的 UTF-8 文本：\(url.path)"
        case .cannotDeleteLastSchedule:
            return "至少保留一份课表"
        }
    }
}

/// 本地多课表库：所有课表是 `schedules/` 下的独立 JSONC 文件，
/// 每份课表的同步配置放在 `sync/<文件名>`，当前选中项记录在 `active-schedule.txt`。
public struct ScheduleLibrary: Sendable {
    public let root: URL
    public let schedulesDirectory: URL
    public let syncDirectory: URL
    public let activeFileURL: URL

    public init(root: URL) {
        let resolved = root.standardizedFileURL
        self.root = resolved
        schedulesDirectory = resolved.appending(path: "schedules", directoryHint: .isDirectory)
        syncDirectory = resolved.appending(path: "sync", directoryHint: .isDirectory)
        activeFileURL = resolved.appending(path: "active-schedule.txt")
    }

    /// 列出 `schedules/` 下的全部课表，按文件名排序。
    public func entries() -> [ScheduleLibraryEntry] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: schedulesDirectory,
            includingPropertiesForKeys: [.isRegularFileKey]
        ) else {
            return []
        }
        return files
            .filter { url in
                guard url.pathExtension.lowercased() == "jsonc",
                      !url.lastPathComponent.hasPrefix(".") else { return false }
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                return values?.isRegularFile ?? false
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { entry(for: $0) }
    }

    public func entry(id: String) -> ScheduleLibraryEntry? {
        entries().first { $0.id == id }
    }

    /// 当前应加载的课表；记录缺失或已失效时使用列表第一份。
    public func activeEntry() -> ScheduleLibraryEntry {
        let all = entries()
        guard !all.isEmpty else {
            return entry(for: schedulesDirectory.appending(path: "schedule.jsonc"))
        }
        guard let raw = try? String(contentsOf: activeFileURL, encoding: .utf8) else {
            return all[0]
        }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.first { $0.id == id } ?? all[0]
    }

    public func setActive(id: String) throws {
        guard entry(id: id) != nil else {
            throw ScheduleLibraryError.scheduleNotFound(id: id)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data((id + "\n").utf8).write(to: activeFileURL, options: .atomic)
    }

    /// 删除课表；若删的是当前课表，把选中记录回退到剩余列表第一份。
    public func deleteSchedule(id: String) throws {
        guard let entry = entry(id: id) else {
            throw ScheduleLibraryError.scheduleNotFound(id: id)
        }
        guard entries().count > 1 else {
            throw ScheduleLibraryError.cannotDeleteLastSchedule
        }
        try FileManager.default.removeItem(at: entry.url)
        let activeID = (try? String(contentsOf: activeFileURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if activeID == id {
            if let first = entries().first {
                try? setActive(id: first.id)
            } else {
                try? FileManager.default.removeItem(at: activeFileURL)
            }
        }
    }

    /// 删除某份课表的同步配置。
    public func deleteSyncSettings(for scheduleURL: URL) {
        try? FileManager.default.removeItem(at: syncSettingsURL(for: scheduleURL))
    }

    /// 每份课表独立的同步配置路径：`sync/<课表文件名>`。
    public func syncSettingsURL(for scheduleURL: URL) -> URL {
        syncDirectory.appending(path: scheduleURL.lastPathComponent)
    }

    /// 把指定课表的文本导出到目标路径。
    public func exportSchedule(id: String, to url: URL) throws {
        guard let entry = entry(id: id) else {
            throw ScheduleLibraryError.scheduleNotFound(id: id)
        }
        guard let text = try? String(contentsOf: entry.url, encoding: .utf8) else {
            throw ScheduleLibraryError.invalidUTF8(url: entry.url)
        }
        try ScheduleFileStore(url: url).save(text: text)
    }

    /// 校验并导入一份课表文本；文件名取来源文件名，重名时追加序号。
    public func importSchedule(sourceName: String,
                               text: String) throws -> ScheduleLibraryEntry {
        do {
            _ = try parseSchedule(jsonc: text)
        } catch {
            throw ScheduleLibraryError.invalidSchedule(error.localizedDescription)
        }
        try FileManager.default.createDirectory(at: schedulesDirectory, withIntermediateDirectories: true)
        let fileName = uniqueFileName(for: sourceName)
        let url = schedulesDirectory.appending(path: fileName)
        try ScheduleFileStore(url: url).save(text: text)
        return entry(for: url)
    }

    /// 把旧布局（根目录 `schedule.jsonc` + `sync.jsonc`，以及带 `schedules/` 前缀的选中记录）
    /// 迁移到统一布局；已迁移时无副作用。
    public func migrateLegacyLayout() throws {
        let fileManager = FileManager.default
        let legacySchedule = root.appending(path: "schedule.jsonc")
        let legacySync = root.appending(path: "sync.jsonc")
        let legacyActive = try? String(contentsOf: activeFileURL, encoding: .utf8)
        let hasLegacySchedule = fileManager.fileExists(atPath: legacySchedule.path)
        let hasLegacySync = fileManager.fileExists(atPath: legacySync.path)
        if !hasLegacySchedule && !hasLegacySync && legacyActive == nil {
            return
        }

        try fileManager.createDirectory(at: schedulesDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: syncDirectory, withIntermediateDirectories: true)

        var migratedName: String?
        if hasLegacySchedule {
            let fileData = try Data(contentsOf: legacySchedule)
            guard String(data: fileData, encoding: .utf8) != nil else {
                throw ScheduleLibraryError.invalidUTF8(url: legacySchedule)
            }
            let fileName = availableMigrationName(startingAt: "schedule.jsonc")
            try ScheduleFileStore(url: schedulesDirectory.appending(path: fileName)).save(
                text: String(decoding: fileData, as: UTF8.self)
            )
            try fileManager.removeItem(at: legacySchedule)
            migratedName = fileName
        }

        if hasLegacySync, let migratedName {
            let target = syncDirectory.appending(path: migratedName)
            if !fileManager.fileExists(atPath: target.path) {
                try fileManager.moveItem(at: legacySync, to: target)
            } else {
                try? fileManager.removeItem(at: legacySync)
            }
        }

        let trimmedActive = legacyActive?.trimmingCharacters(in: .whitespacesAndNewlines)
        var newActive: String?
        if let trimmedActive, !trimmedActive.isEmpty {
            if trimmedActive == "schedule.jsonc" {
                newActive = migratedName ?? trimmedActive
            } else if trimmedActive.hasPrefix("schedules/") {
                newActive = String(trimmedActive.dropFirst("schedules/".count))
            } else if trimmedActive.hasPrefix("sync/") {
                newActive = String(trimmedActive.dropFirst("sync/".count))
            } else {
                newActive = trimmedActive
            }
        } else if let migratedName {
            newActive = migratedName
        }
        if let newActive, !newActive.isEmpty,
           fileManager.fileExists(atPath: schedulesDirectory.appending(path: newActive).path) {
            try Data((newActive + "\n").utf8).write(to: activeFileURL, options: .atomic)
        }
    }

    private func availableMigrationName(startingAt base: String) -> String {
        let stem = URL(fileURLWithPath: base).deletingPathExtension().lastPathComponent
        var candidate = "\(stem).jsonc"
        var index = 2
        while FileManager.default.fileExists(atPath: schedulesDirectory.appending(path: candidate).path)
                || FileManager.default.fileExists(atPath: syncDirectory.appending(path: candidate).path) {
            candidate = "\(stem) \(index).jsonc"
            index += 1
        }
        return candidate
    }

    private func entry(for url: URL) -> ScheduleLibraryEntry {
        let parsed: Schedule? = {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return try? parseSchedule(jsonc: text)
        }()
        let metaName = parsed?.meta.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = url.deletingPathExtension().lastPathComponent
        return ScheduleLibraryEntry(
            id: url.lastPathComponent,
            url: url,
            name: metaName.isEmpty ? fallback : metaName,
            semesterStart: parsed?.meta.semesterStart
        )
    }

    private func uniqueFileName(for sourceName: String) -> String {
        let last = URL(fileURLWithPath: sourceName).lastPathComponent
        var stem = URL(fileURLWithPath: last).deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty { stem = "导入课表" }
        var candidate = "\(stem).jsonc"
        var index = 2
        while FileManager.default.fileExists(atPath: schedulesDirectory.appending(path: candidate).path) {
            candidate = "\(stem) \(index).jsonc"
            index += 1
        }
        return candidate
    }
}
