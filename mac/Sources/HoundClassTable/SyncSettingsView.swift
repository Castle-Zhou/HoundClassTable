import AppKit
import SwiftUI

/// WebDAV 同步设置窗口。密码保存在系统钥匙串，不写入 sync.jsonc。
struct SyncSettingsView: View {
    @ObservedObject var controller: SyncController

    private var subtitle: String {
        let name = controller.scheduleName.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = name.isEmpty ? "" : "当前课表：\(name)。"
        return prefix + "每份课表有独立的同步配置，同步单元是整份课表文件；冲突时不会自动覆盖任何一边。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("WebDAV 同步")
                    .font(.title3.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Form {
                TextField("服务器", text: $controller.settings.server,
                          prompt: Text("https://example.com/dav"))
                TextField("用户名", text: $controller.settings.username)
                SecureField("密码", text: $controller.password,
                            prompt: Text("保存在系统钥匙串"))
                TextField("远端路径", text: $controller.settings.remotePath,
                          prompt: Text("/HoundClassTable/schedule.jsonc"))
                Toggle("保存后自动同步", isOn: $controller.settings.autoSync)
            }
            .formStyle(.grouped)

            if controller.conflictPending {
                VStack(alignment: .leading, spacing: 6) {
                    Label("本地与远端都已修改", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                    HStack {
                        Button("上传本地") {
                            Task { await controller.syncNow(force: .upload) }
                        }
                        Button("下载远端") {
                            Task { await controller.syncNow(force: .download) }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if let errorText = controller.errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                if controller.isSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(controller.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("保存") {
                    controller.saveSettings()
                }
                Button("立即同步") {
                    Task { await controller.syncNow() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.isSyncing)
            }
        }
        .padding(16)
        .frame(width: 520, height: 430)
        .onAppear { controller.reloadSettings() }
    }
}

/// 同步设置窗口的生命周期；关闭后保留实例，菜单可以再次打开。
@MainActor
final class SyncSettingsWindowController: NSObject, NSWindowDelegate {
    private let controller: SyncController
    private var window: NSWindow?

    init(controller: SyncController) {
        self.controller = controller
        super.init()
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: SyncSettingsView(controller: controller))
        let window = NSWindow(contentViewController: hosting)
        window.title = "WebDAV 同步"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        return window
    }
}
