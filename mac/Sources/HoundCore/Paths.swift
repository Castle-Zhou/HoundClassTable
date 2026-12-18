import Foundation

/// 课表库根目录：~/Library/Application Support/HoundClassTable。
public func defaultLibraryRootURL() -> URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
    return support.appending(path: "HoundClassTable", directoryHint: .isDirectory)
}

/// 解析课表文件路径。优先级：显式参数 > 环境变量 HOUNDCLASSTABLE_FILE > 当前选中的课表。
public func resolveScheduleURL(explicit: String? = nil) -> URL {
    if let explicit, !explicit.isEmpty {
        return URL(fileURLWithPath: (explicit as NSString).expandingTildeInPath)
    }
    if let custom = ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_FILE"],
       !custom.isEmpty {
        return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
    }
    return defaultScheduleURL()
}

/// 默认课表路径：多课表库中当前选中的课表；尚未迁移的旧布局回退根目录文件。
public func defaultScheduleURL() -> URL {
    let library = ScheduleLibrary(root: defaultLibraryRootURL())
    if library.entries().isEmpty {
        let legacy = defaultLibraryRootURL().appending(path: "schedule.jsonc")
        if FileManager.default.fileExists(atPath: legacy.path) {
            return legacy
        }
    }
    return library.activeEntry().url
}
