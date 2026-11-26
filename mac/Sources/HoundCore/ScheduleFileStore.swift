import Foundation

public enum ScheduleFileError: Error, Equatable, LocalizedError {
    case fileNotFound(url: URL)
    case invalidUTF8(url: URL)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "课表文件不存在: \(url.path)"
        case .invalidUTF8(let url):
            return "课表文件不是有效的 UTF-8 文本: \(url.path)"
        }
    }
}

/// 课表文件读写封装：读取 UTF-8 文本并解析，保存使用原子写入。
public struct ScheduleFileStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// 读取文件并解析；同时返回原始文本，便于调用方做冲突检测。
    public func load() throws -> (schedule: Schedule, text: String) {
        guard let text = try readCurrentText() else {
            throw ScheduleFileError.fileNotFound(url: url)
        }
        return (try parseSchedule(jsonc: text), text)
    }

    /// 读取磁盘上的当前文本；文件不存在时返回 nil。
    public func readCurrentText() throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ScheduleFileError.invalidUTF8(url: url)
        }
        return text
    }

    /// 原子写入文本；父目录不存在时自动创建。
    public func save(text: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
