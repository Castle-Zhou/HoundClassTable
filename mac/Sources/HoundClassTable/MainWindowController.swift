import AppKit
import Combine
import SwiftUI

/// 唯一的课表主窗口。关闭后保留实例，菜单栏可以再次打开同一个窗口。
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let weekPager: WeekPager
    private var window: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    /// 触控板横向滑动切周：手势事件直接驱动三页轮播。
    private var weekSwipeMonitor: Any?
    private var weekSwipeActive = false

    init(model: AppModel) {
        self.model = model
        self.weekPager = WeekPager(model: model)
        super.init()
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.window?.title = self?.model.schedule?.meta.name ?? "HoundClassTable"
                }
            }
            .store(in: &cancellables)
    }

    /// 从菜单栏打开：若窗口不存在则创建，然后切到当前 Space 并置顶。
    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        installWeekSwipeMonitorIfNeeded()
        window.title = model.schedule?.meta.name ?? "HoundClassTable"
        window.collectionBehavior.insert(.moveToActiveSpace)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: TimetableView(model: model, pager: weekPager))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 1180, height: 780))
        window.minSize = NSSize(width: 900, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        return window
    }

    // MARK: - 触控板横向滑动

    private func installWeekSwipeMonitorIfNeeded() {
        guard weekSwipeMonitor == nil else { return }
        weekSwipeMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) {
            [weak self] event in
            // 只把 Sendable 的标量带进主线程，避免跨隔离传递 NSEvent。
            let windowNumber = event.windowNumber
            let phaseRaw = event.phase.rawValue
            let momentumRaw = event.momentumPhase.rawValue
            let deltaX = event.scrollingDeltaX
            let deltaY = event.scrollingDeltaY
            let consumed = MainActor.assumeIsolated {
                self?.handleWeekSwipe(windowNumber: windowNumber,
                                      phaseRaw: phaseRaw,
                                      momentumRaw: momentumRaw,
                                      deltaX: deltaX,
                                      deltaY: deltaY) ?? false
            }
            return consumed ? nil : event
        }
    }

    /// 返回 true 表示消费该事件，避免横向滚动同时作用到课表网格。
    private func handleWeekSwipe(windowNumber: Int,
                                 phaseRaw: UInt,
                                 momentumRaw: UInt,
                                 deltaX: CGFloat,
                                 deltaY: CGFloat) -> Bool {
        guard let window,
              window.windowNumber == windowNumber,
              window.isKeyWindow else { return false }
        // 文本编辑中的横向滚动保留给编辑器。
        if window.firstResponder is NSTextView { return false }

        let phase = NSEvent.Phase(rawValue: phaseRaw)
        let momentum = NSEvent.Phase(rawValue: momentumRaw)

        if phase.contains(.mayBegin) {
            weekSwipeActive = false
            return false
        }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            if weekSwipeActive {
                weekSwipeActive = false
                weekPager.endDrag()
            }
            return false
        }

        // 只处理触控板手势本身，忽略鼠标滚轮与惯性阶段。
        guard !phase.isEmpty, momentum.isEmpty else { return false }
        guard abs(deltaX) > abs(deltaY) * 1.5, abs(deltaX) > 0.1 else {
            return false
        }

        if !weekSwipeActive {
            weekSwipeActive = weekPager.beginDrag()
            guard weekSwipeActive else { return false }
        }
        weekPager.drag(deltaX: deltaX)
        return true
    }
}
