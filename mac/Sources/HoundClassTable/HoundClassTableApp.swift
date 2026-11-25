import HoundCore
import SwiftUI

@main
@MainActor
struct HoundClassTableApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model: AppModel
    @StateObject private var bar: BarPanelController
    @StateObject private var webService: WebServiceController
    private let mainWindow: MainWindowController

    init() {
        let model = AppModel()
        let webService = WebServiceController(model: model)
        _model = StateObject(wrappedValue: model)
        _bar = StateObject(wrappedValue: BarPanelController(model: model))
        _webService = StateObject(wrappedValue: webService)
        mainWindow = MainWindowController(model: model)
        webService.start()
    }

    var body: some Scene {
        // 只有菜单栏附属项；主窗口是 AppKit 管理的单例，按需创建。
        MenuBarExtra {
            MenuBarContent(model: model, bar: bar, mainWindow: mainWindow,
                           webService: webService)
        } label: {
            Label("课表", systemImage: "calendar")
        }
        .menuBarExtraStyle(.menu)
    }
}
