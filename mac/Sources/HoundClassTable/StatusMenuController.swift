import AppKit
import Combine
import HoundCore
import SwiftUI

/// 菜单栏状态项与原生 NSMenu。
/// 顶部当前课状态为自定义视图，其余课程列表与操作全部是原生菜单项。
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let mainWindow: MainWindowController
    private let webService: WebServiceController
    private let syncController: SyncController
    private let syncSettingsWindow: SyncSettingsWindowController

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var cancellables = Set<AnyCancellable>()
    private let rightBlockWidth: CGFloat = 44

    init(model: AppModel, mainWindow: MainWindowController,
         webService: WebServiceController, syncController: SyncController) {
        self.model = model
        self.mainWindow = mainWindow
        self.webService = webService
        self.syncController = syncController
        self.syncSettingsWindow = SyncSettingsWindowController(controller: syncController)
        self.statusItem = NSStatusBar.system.statusItem(withLength: 150)
        super.init()

        if let button = statusItem.button {
            button.image = nil
            button.title = ""
            // 不使用 toolTip：状态栏项的悬停提示会作为独立小窗停留/跨 Space 重现。
            // 无障碍名称仍然保留，VoiceOver 可以读出用途。
            button.setAccessibilityLabel("课表")

            let itemView = PassthroughHostingView(rootView: MenuBarItemView(model: model))
            itemView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(itemView)
            NSLayoutConstraint.activate([
                itemView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
                itemView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
                itemView.topAnchor.constraint(equalTo: button.topAnchor),
                itemView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            ])
        }
        menu.delegate = self
        statusItem.menu = menu
        model.onLayoutChanged = { [weak self] in
            self?.updateStatusItemLength()
        }

        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                DispatchQueue.main.async { self?.updateStatusItemLength() }
            }
            .store(in: &cancellables)

        updateStatusItemLength()
    }

    /// 根据简称/右侧内容的实际宽度调整菜单栏项宽度。
    private func updateStatusItemLength() {
        let padding: CGFloat = 6
        let gap: CGFloat = 4
        let nameFont = NSFont.menuBarFont(ofSize: 0)

        let width: CGFloat
        switch model.barPhase {
        case .current(let block):
            let name = model.shortName(for: block.entry)
            let nameWidth = (name as NSString).size(withAttributes: [.font: nameFont]).width
            let leftWidth = 6 + 3 + nameWidth
            width = leftWidth + gap + rightBlockWidth + padding

        case .next(let block, let minutesUntil):
            let name = model.shortName(for: block.entry)
            let nameWidth = (name as NSString).size(withAttributes: [.font: nameFont]).width
            let leftWidth = 6 + 3 + nameWidth
            let label = MenuBarItemView.nextLabel(block, minutesUntil: minutesUntil)
            let labelWidth = (label as NSString)
                .size(withAttributes: [.font: NSFont.systemFont(ofSize: 8)]).width
            width = leftWidth + gap + max(36, labelWidth) + padding
        case .finished:
            let text = model.todayBlocks.isEmpty ? "今天没课" : "课程结束"
            let textWidth = (text as NSString)
                .size(withAttributes: [.font: NSFont.menuBarFont(ofSize: 0)]).width
            width = 10 + 5 + textWidth + padding
        }

        // 状态栏按钮自身有一点内边距，额外留出少量余量。
        statusItem.length = min(max(60, width + 6), 190)
        // 菜单宽度也在模型变化时同步，避免首次打开使用上一轮宽度。
        menu.minimumWidth = preferredMenuWidth()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // 不在菜单即将展示时改状态项长度：AppKit 会按旧 frame 定位菜单，
        // 导致菜单跑到状态项右侧。长度已由模型变化和 onLayoutChanged 提前同步。
        menu.removeAllItems()
        let width = preferredMenuWidth()
        menu.minimumWidth = width
        addStatusView(to: menu, width: width)
        menu.addItem(.separator())
        addTodaySection(to: menu)
        menu.addItem(.separator())
        addActions(to: menu)
    }

    // MARK: - 顶部自绘状态

    private func addStatusView(to menu: NSMenu, width: CGFloat) {
        let item = NSMenuItem()
        let hosting = NSHostingView(rootView: MenuStatusView(model: model, width: width))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        let fitting = hosting.fittingSize
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: max(1, fitting.height))
        item.view = hosting
        item.isEnabled = false
        menu.addItem(item)
    }

    /// 按最长的课程/操作标题计算菜单宽度，让顶部自绘区撑满整个菜单。
    private func preferredMenuWidth() -> CGFloat {
        let font = NSFont.menuFont(ofSize: 0)
        var textWidth: CGFloat = 0

        for block in model.todayBlocks {
            let width = (courseTitle(block) as NSString)
                .size(withAttributes: [.font: font]).width
            textWidth = max(textWidth, width)
        }
        for title in ["显示主窗口", "在浏览器中打开课表", "立即同步", "同步设置…",
                      "重新加载课表", "在访达中显示课表文件", "退出 HoundClassTable"] {
            let width = (title as NSString)
                .size(withAttributes: [.font: font]).width
            textWidth = max(textWidth, width)
        }

        // 原生菜单项的图片、左右内边距与安全余量。
        return max(340, textWidth + 72)
    }

    // MARK: - 今日课程（原生菜单项）

    private func addTodaySection(to menu: NSMenu) {
        if model.todayBlocks.isEmpty {
            let item = NSMenuItem(title: "今天没有课", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return
        }

        for block in model.todayBlocks {
            let title = courseTitle(block)
            let item = NSMenuItem(title: title,
                                  action: #selector(openMainWindow),
                                  keyEquivalent: "")
            item.target = self
            item.image = colorMarker(block.subject?.color ?? "#8E8E93",
                                     isCurrent: block.isCurrent)

            // 当前课用三角形标记 + 加粗，不使用原生勾选，避免额外缩进。
            let baseFont = NSFont.menuFont(ofSize: 0)
            let font = block.isCurrent
                ? NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
                : baseFont
            item.attributedTitle = NSAttributedString(
                string: title,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.labelColor,
                ]
            )
            menu.addItem(item)
        }
    }

    private func courseTitle(_ block: TodayBlock) -> String {
        let name = block.subject?.name ?? block.entry.subject
        var title = "\(block.start)–\(block.end)  \(name) · \(block.title)"
        if let location = block.entry.location, !location.isEmpty {
            title += " · \(location)"
        }
        if block.isCurrent {
            title += " · 正在上"
        }
        return title
    }

    /// 原生菜单项左侧的课程标记：普通课为竖色条，当前课为右向等边三角形。
    /// 两者共用 16pt 宽画布并左对齐，菜单项的图片列宽度和文字起点不变。
    private func colorMarker(_ hex: String, isCurrent: Bool) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size)
        image.lockFocus()
        let color = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? .systemGray

        if isCurrent {
            // 实心三角形占 10pt 高，在 16pt 画布里垂直居中留出视觉内边距；
            // 用“填充内三角 + 圆角描边”得到圆角半径 1.5 的外形。
            let height: CGFloat = 10
            let radius: CGFloat = 1.5
            let originY = (size.height - height) / 2
            let innerHeight = height - radius * 2
            let innerWidth = innerHeight * sqrt(3) / 2
            let triangle = NSBezierPath()
            triangle.move(to: NSPoint(x: radius, y: originY + radius))
            triangle.line(to: NSPoint(x: radius, y: originY + height - radius))
            triangle.line(to: NSPoint(x: radius + innerWidth, y: originY + height / 2))
            triangle.close()
            triangle.lineJoinStyle = .round
            triangle.lineWidth = radius * 2

            color.setFill()
            color.setStroke()
            triangle.fill()
            triangle.stroke()
        } else {
            color.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: 4, height: 16),
                         xRadius: 2, yRadius: 2).fill()
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    // MARK: - 操作（原生菜单项）

    private func addActions(to menu: NSMenu) {
        addAction("显示主窗口", systemImage: "macwindow", #selector(openMainWindow), to: menu)

        if webService.isRunning {
            addAction("在浏览器中打开课表", systemImage: "safari",
                      #selector(openBrowser), to: menu)
        } else {
            let item = NSMenuItem(title: "Web 服务不可用", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        addAction("重新加载课表", systemImage: "arrow.clockwise",
                  #selector(reloadSchedule), to: menu)
        addAction("在访达中显示课表文件", systemImage: "folder",
                  #selector(revealSchedule), to: menu)

        menu.addItem(.separator())
        addAction("立即同步", systemImage: "arrow.triangle.2.circlepath",
                  #selector(syncNow), to: menu)
        addAction("同步设置…", systemImage: "gearshape",
                  #selector(openSyncSettings), to: menu)

        menu.addItem(.separator())
        addAction("退出 HoundClassTable", systemImage: "power", #selector(quit), to: menu)
    }

    private func addAction(_ title: String, systemImage: String,
                           _ action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil) {
            image.isTemplate = true
            item.image = image
        }
        menu.addItem(item)
    }

    // MARK: - 动作

    @objc private func openMainWindow() {
        mainWindow.show()
    }

    @objc private func openBrowser() {
        if let url = webService.browserURL {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func reloadSchedule() {
        model.reload()
    }

    @objc private func revealSchedule() {
        NSWorkspace.shared.activateFileViewerSelecting([model.fileURL])
    }

    @objc private func openSyncSettings() {
        syncSettingsWindow.show()
    }

    @objc private func syncNow() {
        Task {
            await syncController.syncNow()
            if syncController.conflictPending {
                presentSyncConflict()
            } else if let error = syncController.errorText {
                presentSyncError(error)
            }
        }
    }

    private func presentSyncConflict() {
        let alert = NSAlert()
        alert.messageText = "同步冲突"
        alert.informativeText = "本地与远端都相对上次同步发生了修改。选择保留哪一边。"
        alert.addButton(withTitle: "上传本地")
        alert.addButton(withTitle: "下载远端")
        alert.addButton(withTitle: "取消")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { await syncController.syncNow(force: .upload) }
        case .alertSecondButtonReturn:
            Task { await syncController.syncNow(force: .download) }
        default:
            break
        }
    }

    private func presentSyncError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "同步失败"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
        syncController.clearError()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}
