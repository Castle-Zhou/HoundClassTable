import Foundation

/// 解析课表文件路径。优先级：显式参数 > 环境变量 HOUNDCLASSTABLE_FILE > 平台默认。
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

/// 平台默认路径：~/Library/Application Support/HoundClassTable/schedule.jsonc。
public func defaultScheduleURL() -> URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
    return support
        .appending(path: "HoundClassTable", directoryHint: .isDirectory)
        .appending(path: "schedule.jsonc")
}
