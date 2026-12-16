import AppKit

/// 让 SwiftPM 直接启动的可执行文件表现为菜单栏附属 App：
/// 不在 Dock 显示、不自动打开主窗口、关闭主窗口后仍驻留菜单栏。
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var webService: WebServiceController?
    private var mainWindow: MainWindowController?
    private var statusMenu: StatusMenuController?
    private var syncController: SyncController?

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // accessory：无 Dock 图标、不进入 Cmd+Tab，但可以显示普通窗口。
        NSApp.setActivationPolicy(.accessory)

        // 开发/自动化验证入口：不修改系统外观也能检查深色/浅色界面。
        switch ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_APPEARANCE"]?.lowercased() {
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        default:
            break
        }

        installMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppModel()
        let webService = WebServiceController(model: model)
        let mainWindow = MainWindowController(model: model)
        let syncController = SyncController(model: model)
        let statusMenu = StatusMenuController(model: model,
                                              mainWindow: mainWindow,
                                              webService: webService,
                                              syncController: syncController)
        model.onDidSave = { [weak syncController] in
            syncController?.autoSyncAfterSave()
        }
        model.onActiveScheduleChanged = { [weak syncController] in
            syncController?.reloadSettings()
        }
        self.model = model
        self.webService = webService
        self.mainWindow = mainWindow
        self.syncController = syncController
        self.statusMenu = statusMenu
        webService.start()

        // 开发/自动化验证入口：菜单栏项被系统隐藏时也能直接打开主窗口。
        if ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_SHOW_WINDOW"] == "1" {
            mainWindow.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        webService?.stop()
    }

    /// 提供最基本的应用菜单，让 Cmd+W 能关闭主窗口、Cmd+Q 能退出。
    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "退出 HoundClassTable",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        fileMenu.addItem(withTitle: "关闭窗口",
                         action: #selector(NSWindow.performClose(_:)),
                         keyEquivalent: "w")
        fileItem.submenu = fileMenu

        NSApp.mainMenu = mainMenu
    }

    /// 关闭主窗口后不退出，菜单栏仍然可用。
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
