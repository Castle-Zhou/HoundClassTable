import AppKit
import SwiftUI

/// 唯一的课表主窗口。关闭后保留实例，菜单栏可以再次打开同一个窗口。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    /// 从菜单栏打开：若窗口不存在则创建，然后切到当前 Space 并置顶。
    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        window.title = model.schedule?.meta.name ?? "HoundClassTable"
        window.collectionBehavior.insert(.moveToActiveSpace)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: TimetableView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1180, height: 780))
        window.minSize = NSSize(width: 900, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        return window
    }
}
