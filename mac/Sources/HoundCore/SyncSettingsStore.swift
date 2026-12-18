import Foundation
import Security

/// 同步配置的默认位置：统一课表库中为 `sync/<课表文件名>`；
/// 其他独立课表路径沿用同目录 `sync.jsonc`。
public func defaultSyncSettingsURL(scheduleURL: URL) -> URL {
    let url = scheduleURL.standardizedFileURL
    let parent = url.deletingLastPathComponent()
    if parent.lastPathComponent == "schedules" {
        let root = parent.deletingLastPathComponent()
        return root.appending(path: "sync", directoryHint: .isDirectory)
            .appending(path: url.lastPathComponent)
    }
    return parent.appending(path: "sync.jsonc")
}

/// 解析同步配置路径。优先级：显式参数 > HOUNDCLASSTABLE_SYNC_FILE > 课表同目录。
public func resolveSyncSettingsURL(scheduleURL: URL, explicit: String? = nil) -> URL {
    if let explicit, !explicit.isEmpty {
        return URL(fileURLWithPath: (explicit as NSString).expandingTildeInPath)
    }
    if let custom = ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_SYNC_FILE"],
       !custom.isEmpty {
        return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
    }
    return defaultSyncSettingsURL(scheduleURL: scheduleURL)
}

/// `sync.jsonc` 读写。文件使用 JSONC 语法，保存时输出纯 JSON（仍是 UTF-8 可读文本）。
public struct SyncSettingsStore: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// 文件不存在时返回默认配置；格式非法时抛错，避免静默覆盖用户配置。
    public func load(defaultRemotePath: String? = nil) throws -> SyncSettings {
        guard FileManager.default.fileExists(atPath: url.path) else {
            var defaults = SyncSettings()
            if let defaultRemotePath, !defaultRemotePath.isEmpty {
                defaults.remotePath = defaultRemotePath
            }
            return defaults
        }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw ScheduleFileError.invalidUTF8(url: url)
        }
        let json = try stripJsoncComments(text)
        return try JSONDecoder().decode(SyncSettings.self, from: Data(json.utf8))
    }

    /// 原子写入配置；父目录不存在时自动创建。
    public func save(_ settings: SyncSettings) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(settings)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
    }
}

/// 密码保存在系统钥匙串，配置文件只保存服务器与用户名。
public struct KeychainPasswordStore: SyncPasswordStore {
    public static let service = "com.houndclasstable.app.webdav"

    public init() {}

    public func password(server: String, username: String) throws -> String? {
        var query = baseQuery(server: server, username: username)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        guard let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setPassword(_ password: String?, server: String, username: String) throws {
        let query = baseQuery(server: server, username: username)
        guard let password, !password.isEmpty else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError(status: status)
            }
            return
        }

        let value = [kSecValueData as String: Data(password.utf8)]
        let updateStatus = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = Data(password.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if updateStatus != errSecSuccess {
            throw KeychainError(status: updateStatus)
        }
    }

    private func baseQuery(server: String, username: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: "\(server)|\(username)",
        ]
    }
}

public struct KeychainError: Error, LocalizedError, Sendable {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String?
        return "钥匙串错误 \(status)\(message.map { ": \($0)" } ?? "")"
    }
}
