import Foundation

/// 强制同步方向，用于用户明确选择“上传本地”或“下载远端”。
public enum SyncForce: Equatable, Sendable {
    case none
    case upload
    case download
}

public struct SyncResult: Equatable, Sendable {
    public enum Outcome: String, Equatable, Sendable {
        case noop
        case uploaded
        case downloaded
    }

    public let outcome: Outcome
    /// 同步完成后本地内容的 SHA-256。
    public let hash: String

    public init(outcome: Outcome, hash: String) {
        self.outcome = outcome
        self.hash = hash
    }
}

/// 以整个 `schedule.jsonc` 为单位的同步服务，冲突规则见 `docs/runtime.md`。
///
/// 服务只读写磁盘文件；调用方负责在同步前保存内存修改、在下载后重新加载课表。
public struct ScheduleSyncService: Sendable {
    public let scheduleStore: ScheduleFileStore
    public let settingsStore: SyncSettingsStore
    public let passwordStore: any SyncPasswordStore
    public let transport: any WebDAVTransport

    public init(scheduleStore: ScheduleFileStore,
                settingsStore: SyncSettingsStore,
                passwordStore: any SyncPasswordStore = KeychainPasswordStore(),
                transport: any WebDAVTransport = URLSessionTransport()) {
        self.scheduleStore = scheduleStore
        self.settingsStore = settingsStore
        self.passwordStore = passwordStore
        self.transport = transport
    }

    /// 执行一次同步。冲突时抛 `SyncError.conflict`，不写任何一边。
    public func sync(force: SyncForce = .none) async throws -> SyncResult {
        var settings = try settingsStore.load()
        guard settings.isConfigured else { throw SyncError.notConfigured }

        let password = try resolvedPassword(settings: settings)
        guard let password, !password.isEmpty else { throw SyncError.missingPassword }

        guard let localText = try scheduleStore.readCurrentText() else {
            throw SyncError.missingLocalSchedule
        }
        let localHash = syncHash(localText)

        let client = WebDAVClient(server: settings.server,
                                  remotePath: settings.normalizedRemotePath,
                                  username: settings.username,
                                  password: password,
                                  transport: transport)
        let remoteText = try await client.download()
        let remoteHash = remoteText.map(syncHash)

        let action: SyncAction
        switch force {
        case .upload:
            action = .upload
        case .download:
            action = .download
        case .none:
            action = planSync(localHash: localHash,
                              remoteHash: remoteHash,
                              baselineHash: settings.lastSyncedHash)
        }

        switch action {
        case .conflict:
            throw SyncError.conflict

        case .noop:
            if settings.lastSyncedHash != localHash {
                settings.lastSyncedHash = localHash
                try settingsStore.save(settings)
            }
            return SyncResult(outcome: .noop, hash: localHash)

        case .upload:
            try await client.upload(localText)
            settings.lastSyncedHash = localHash
            try settingsStore.save(settings)
            return SyncResult(outcome: .uploaded, hash: localHash)

        case .download:
            guard let remoteText, let remoteHash else { throw SyncError.remoteMissing }
            do {
                _ = try parseSchedule(jsonc: remoteText)
            } catch {
                throw SyncError.invalidRemoteSchedule(error.localizedDescription)
            }
            try scheduleStore.save(text: remoteText)
            settings.lastSyncedHash = remoteHash
            try settingsStore.save(settings)
            return SyncResult(outcome: .downloaded, hash: remoteHash)
        }
    }

    /// 删除远端同步文件并清空同步基线；远端不存在视为成功。
    public func deleteRemote() async throws {
        var settings = try settingsStore.load()
        guard settings.isConfigured else { throw SyncError.notConfigured }
        let password = try resolvedPassword(settings: settings)
        guard let password, !password.isEmpty else { throw SyncError.missingPassword }
        let client = WebDAVClient(server: settings.server,
                                  remotePath: settings.normalizedRemotePath,
                                  username: settings.username,
                                  password: password,
                                  transport: transport)
        try await client.delete()
        settings.lastSyncedHash = nil
        try settingsStore.save(settings)
    }

    /// 配置里保存失败时不阻塞同步；钥匙串不可用时才由调用方决定是否提示。
    private func resolvedPassword(settings: SyncSettings) throws -> String? {
        if let stored = try passwordStore.password(server: settings.server,
                                                   username: settings.username),
           !stored.isEmpty {
            return stored
        }
        let environment = ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_WEBDAV_PASSWORD"]
        return environment?.isEmpty == false ? environment : nil
    }
}
