import CryptoKit
import Foundation

/// 一次同步应执行的动作。判定规则见 `docs/runtime.md`。
public enum SyncAction: Equatable, Sendable {
    case noop
    case upload
    case download
    case conflict
}

/// 根据本地、远端与上次同步基线计算同步动作。
///
/// - 远端不存在时上传本地；即使存在基线，也按“远端被删除后恢复”处理。
/// - 没有基线时，两边内容相同视为已同步，否则要求用户选择方向。
/// - 两边都相对基线变化且内容不同视为冲突。
public func planSync(localHash: String, remoteHash: String?, baselineHash: String?) -> SyncAction {
    guard let remoteHash else { return .upload }
    guard let baselineHash else {
        return localHash == remoteHash ? .noop : .conflict
    }

    let localChanged = localHash != baselineHash
    let remoteChanged = remoteHash != baselineHash
    switch (localChanged, remoteChanged) {
    case (false, false):
        return .noop
    case (true, false):
        return .upload
    case (false, true):
        return .download
    case (true, true):
        return localHash == remoteHash ? .noop : .conflict
    }
}

/// 每份课表默认的远端路径：按课表文件名生成，避免多份课表指向同一个云端文件。
public func defaultRemotePath(forScheduleURL scheduleURL: URL) -> String {
    "/HoundClassTable/\(scheduleURL.lastPathComponent)"
}

/// 课表文本的 SHA-256（UTF-8 字节），用作同步基线。
public func syncHash(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8))
        .map { String(format: "%02x", $0) }
        .joined()
}

/// 同步配置。保存在课表同目录的 `sync.jsonc`，不参与同步。
public struct SyncSettings: Codable, Equatable, Sendable {
    /// WebDAV 服务器根地址，可带路径前缀。
    public var server: String
    public var username: String
    /// 相对 server 的文件路径，允许包含多级目录。
    public var remotePath: String
    /// 保存成功后是否自动上传。
    public var autoSync: Bool
    /// 上次成功同步时的内容 SHA-256；nil 表示尚未建立基线。
    public var lastSyncedHash: String?

    public init(server: String = "",
                username: String = "",
                remotePath: String = "/HoundClassTable/schedule.jsonc",
                autoSync: Bool = true,
                lastSyncedHash: String? = nil) {
        self.server = server
        self.username = username
        self.remotePath = remotePath
        self.autoSync = autoSync
        self.lastSyncedHash = lastSyncedHash
    }

    /// 服务器、用户名与远端路径都已填写。
    public var isConfigured: Bool {
        !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !remotePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 去掉前导斜杠，供 URL.appending(path:) 拼接。
    public var normalizedRemotePath: String {
        remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

/// 密码存储：密码不进入 `sync.jsonc`。测试可以换成内存实现。
public protocol SyncPasswordStore: Sendable {
    func password(server: String, username: String) throws -> String?
    func setPassword(_ password: String?, server: String, username: String) throws
}

/// 同步失败原因。
public enum SyncError: Error, Equatable, LocalizedError, Sendable {
    case notConfigured
    case missingPassword
    case missingLocalSchedule
    case invalidServerURL(String)
    case unauthorized
    case conflict
    case remoteMissing
    case invalidRemoteSchedule(String)
    case server(status: Int, message: String)
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置 WebDAV 同步"
        case .missingPassword:
            return "缺少 WebDAV 密码，请在同步设置中填写"
        case .missingLocalSchedule:
            return "本地课表文件不存在"
        case .invalidServerURL(let value):
            return "WebDAV 服务器地址非法: \(value)"
        case .unauthorized:
            return "WebDAV 认证失败，请检查用户名与密码"
        case .conflict:
            return "本地与远端都已修改，需要选择上传或下载"
        case .remoteMissing:
            return "远端课表不存在，无法下载"
        case .invalidRemoteSchedule(let reason):
            return "远端课表格式非法: \(reason)"
        case .server(let status, let message):
            return message.isEmpty ? "WebDAV 服务器返回 HTTP \(status)" : "WebDAV 服务器返回 HTTP \(status): \(message)"
        case .transport(let message):
            return "网络请求失败: \(message)"
        }
    }
}
