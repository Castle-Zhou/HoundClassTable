import Combine
import Foundation
import HoundCore
import SwiftUI

/// WebDAV 同步的界面状态：配置、密码、运行状态与冲突待选择标记。
@MainActor
final class SyncController: ObservableObject {
    @Published var settings: SyncSettings
    @Published var password: String = ""
    @Published private(set) var isSyncing = false
    @Published private(set) var statusText = "未同步"
    @Published private(set) var conflictPending = false
    @Published private(set) var errorText: String?
    /// 当前同步配置所属的课表名。
    @Published private(set) var scheduleName = ""

    private weak var model: AppModel?
    private let passwordStore: KeychainPasswordStore

    private var scheduleStore: ScheduleFileStore? {
        model.map { ScheduleFileStore(url: $0.fileURL) }
    }

    private var settingsStore: SyncSettingsStore? {
        model.map { SyncSettingsStore(url: $0.syncSettingsURL) }
    }

    init(model: AppModel) {
        self.model = model
        passwordStore = KeychainPasswordStore()
        let store = SyncSettingsStore(url: model.syncSettingsURL)
        settings = (try? store.load(defaultRemotePath: model.syncDefaultRemotePath))
            ?? SyncSettings(remotePath: model.syncDefaultRemotePath)
        password = (try? passwordStore.password(server: settings.server,
                                                username: settings.username)) ?? ""
        scheduleName = model.schedule?.meta.name ?? ""
    }

    /// 重新读取配置文件与钥匙串；用于打开设置窗口或切换课表时同步外部修改。
    func reloadSettings() {
        guard let model, let settingsStore else { return }
        do {
            settings = try settingsStore.load(defaultRemotePath: model.syncDefaultRemotePath)
            password = try passwordStore.password(server: settings.server,
                                                  username: settings.username) ?? ""
            scheduleName = model.schedule?.meta.name ?? ""
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 校验并保存配置与密码，返回是否可以继续同步。
    @discardableResult
    func saveSettings() -> Bool {
        let server = settings.server.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = settings.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let remotePath = settings.remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !server.isEmpty, !username.isEmpty, !remotePath.isEmpty else {
            errorText = "服务器、用户名与远端路径都不能为空"
            return false
        }
        guard let url = URL(string: server),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            errorText = "WebDAV 服务器地址非法"
            return false
        }

        settings.server = server
        settings.username = username
        settings.remotePath = remotePath
        guard let settingsStore else {
            errorText = "课表尚未加载"
            return false
        }
        if let model,
           let conflict = model.conflictingScheduleName(
               server: server,
               remotePath: remotePath,
               excluding: model.activeScheduleID
           ) {
            errorText = "远端路径已被课表「\(conflict)」使用"
            return false
        }
        do {
            // 配置未变时保留磁盘上的同步基线；服务器或远端路径变化后旧基线失效。
            let disk = try settingsStore.load(defaultRemotePath: model?.syncDefaultRemotePath)
            if disk.server != server || disk.username != username || disk.remotePath != remotePath {
                settings.lastSyncedHash = nil
            } else if settings.lastSyncedHash == nil {
                settings.lastSyncedHash = disk.lastSyncedHash
            }
            try passwordStore.setPassword(password.isEmpty ? nil : password,
                                          server: server, username: username)
            try settingsStore.save(settings)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    /// 手动或自动同步。冲突只标记状态，绝不自动覆盖任何一边。
    func syncNow(force: SyncForce = .none) async {
        guard !isSyncing else { return }
        guard let model else { return }
        guard !model.isDirty else {
            errorText = "有未保存的修改，请先保存课表"
            return
        }
        guard saveSettings() else { return }
        guard let scheduleStore, let settingsStore else { return }

        isSyncing = true
        conflictPending = false
        errorText = nil
        statusText = "同步中…"
        defer { isSyncing = false }

        let service = ScheduleSyncService(scheduleStore: scheduleStore,
                                          settingsStore: settingsStore,
                                          passwordStore: passwordStore)
        do {
            let result = try await service.sync(force: force)
            settings.lastSyncedHash = result.hash
            switch result.outcome {
            case .noop:
                statusText = "已是最新"
            case .uploaded:
                statusText = "已上传"
            case .downloaded:
                model.reloadDiscardingChanges()
                statusText = "已下载远端课表"
            }
        } catch let error as SyncError where error == .conflict {
            conflictPending = true
            statusText = "本地与远端都已修改"
        } catch {
            errorText = error.localizedDescription
            statusText = "同步失败"
        }
    }

    /// 保存成功后根据配置自动同步；失败只记录状态，不弹窗打断编辑。
    func autoSyncAfterSave() {
        guard settings.autoSync, settings.isConfigured, !isSyncing else { return }
        Task { await syncNow() }
    }

    func clearError() {
        errorText = nil
    }
}
