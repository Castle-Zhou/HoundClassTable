import Foundation

/// 多课表库中的一个课表文件。
public struct ScheduleLibraryEntry: Identifiable, Equatable, Sendable {
    /// 相对库根目录的路径：默认文件为文件名，其余为 `schedules/<文件名>`。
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

/// 本地多课表库：默认课表保持在原路径，其余课表放在同目录 `schedules/` 下。
/// 当前选中的课表 id 记录在 `active-schedule.txt`，缺失或失效时使用列表第一份。
public struct ScheduleLibrary: Sendable {
    public let root: URL
    public let defaultURL: URL
    public let libraryDirectory: URL
    public let syncDirectory: URL
    public let activeFileURL: URL

    public init(defaultURL: URL) {
        let resolved = defaultURL.standardizedFileURL
        self.defaultURL = resolved
        let root = resolved.deletingLastPathComponent()
        self.root = root
        libraryDirectory = root.appending(path: "schedules", directoryHint: .isDirectory)
        syncDirectory = root.appending(path: "sync", directoryHint: .isDirectory)
        activeFileURL = root.appending(path: "active-schedule.txt")
    }

    public var defaultID: String {
        defaultURL.lastPathComponent
    }

    /// 列出本地实际存在的课表：默认文件排第一，其余按文件名排序。
    public func entries() -> [ScheduleLibraryEntry] {
        var result: [ScheduleLibraryEntry] = []
        if FileManager.default.fileExists(atPath: defaultURL.path) {
            result.append(entry(for: defaultURL,
                                id: defaultID,
                                fallbackName: "课表"))
        }
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: libraryDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return result
        }
        for url in files.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard url.pathExtension.lowercased() == "jsonc" else { continue }
            let name = url.lastPathComponent
            guard !name.hasPrefix(".") else { continue }
            result.append(entry(for: url,
                                id: "schedules/\(name)",
                                fallbackName: url.deletingPathExtension().lastPathComponent))
        }
        return result
    }

    public func entry(id: String) -> ScheduleLibraryEntry? {
        entries().first { $0.id == id }
    }

    /// 当前应加载的课表；记录缺失或已失效时使用列表第一份。
    public func activeEntry() -> ScheduleLibraryEntry {
        let all = entries()
        guard !all.isEmpty else {
            return entry(for: defaultURL, id: defaultID, fallbackName: "课表")
        }
        guard let raw = try? String(contentsOf: activeFileURL, encoding: .utf8) else {
            return all[0]
        }
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, let matched = all.first(where: { $0.id == id }) else {
            return all[0]
        }
        return matched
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

    /// 每份课表独立的同步配置路径；默认文件沿用旧的位置 `sync.jsonc`。
    public func syncSettingsURL(for scheduleURL: URL) -> URL {
        let url = scheduleURL.standardizedFileURL
        if url.path == defaultURL.path {
            return root.appending(path: "sync.jsonc")
        }
        let stem = url.deletingPathExtension().lastPathComponent
        return syncDirectory.appending(path: "\(stem).jsonc")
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
        try FileManager.default.createDirectory(at: libraryDirectory, withIntermediateDirectories: true)
        let fileName = uniqueFileName(for: sourceName)
        let url = libraryDirectory.appending(path: fileName)
        try ScheduleFileStore(url: url).save(text: text)
        return entry(for: url,
                     id: "schedules/\(fileName)",
                     fallbackName: url.deletingPathExtension().lastPathComponent)
    }

    private func entry(for url: URL,
                       id: String,
                       fallbackName: String) -> ScheduleLibraryEntry {
        let parsed: Schedule? = {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return try? parseSchedule(jsonc: text)
        }()
        let metaName = parsed?.meta.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ScheduleLibraryEntry(
            id: id,
            url: url,
            name: metaName.isEmpty ? fallbackName : metaName,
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
        while FileManager.default.fileExists(atPath: libraryDirectory.appending(path: candidate).path) {
            candidate = "\(stem) \(index).jsonc"
            index += 1
        }
        return candidate
    }
}
