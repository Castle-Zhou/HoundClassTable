import AppKit
import HoundCore
import SwiftUI

/// 菜单栏下拉内容：今日课程与常用操作。
/// 使用系统菜单样式；课程行是普通 Button，左侧用彩色圆点标识科目。
struct MenuBarContent: View {
    @ObservedObject var model: AppModel
    @ObservedObject var bar: BarPanelController
    let mainWindow: MainWindowController
    @ObservedObject var webService: WebServiceController

    var body: some View {
        Section("今天 · 第 \(model.now?.week ?? 1) 周") {
            if model.todayBlocks.isEmpty {
                Text("今天没有课")
            } else {
                ForEach(model.todayBlocks) { block in
                    Button {
                        mainWindow.show()
                    } label: {
                        Label {
                            Text(courseTitle(block))
                        } icon: {
                            Image(nsImage: colorDot(block.subject?.color ?? "#8E8E93", filled: block.isCurrent))
                        }
                    }
                }
            }
        }

        Divider()

        Button("显示主窗口") {
            mainWindow.show()
        }
        Button("在浏览器中打开课表") {
            if let url = webService.browserURL {
                NSWorkspace.shared.open(url)
            }
        }
        .disabled(!webService.isRunning)
        Text(webStatus)
        Button(bar.isVisible ? "隐藏悬浮 Bar" : "显示悬浮 Bar") {
            bar.toggle()
        }
        Button("重新加载课表") {
            model.reload()
        }
        Button("在访达中显示课表文件") {
            NSWorkspace.shared.activateFileViewerSelecting([model.fileURL])
        }

        Divider()

        Button("退出 HoundClassTable") {
            NSApplication.shared.terminate(nil)
        }
    }

    /// Web 服务状态行：运行中显示端口，失败显示原因，其余为过渡状态。
    private var webStatus: String {
        switch webService.state {
        case .running(let port):
            return "Web 服务：运行中（\(port)）"
        case .failed(let reason):
            return "Web 服务不可用：\(reason)"
        case .starting:
            return "Web 服务：启动中…"
        case .idle:
            return "Web 服务：已停止"
        }
    }

    /// 单行菜单项标题：时间段 + 科目 + 节次 + 教室，正在上时追加标记。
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

    /// 生成非模板的科目色圆点：正在上为实心，其他为空心圆环。
    private func colorDot(_ hex: String, filled: Bool) -> NSImage {
        let size = NSSize(width: 10, height: 10)
        let image = NSImage(size: size)
        image.lockFocus()
        let color = NSColor(Color(hex: hex)).usingColorSpace(.sRGB) ?? .systemGray
        let rect = NSRect(x: 1, y: 1, width: 8, height: 8)
        let path = NSBezierPath(ovalIn: rect)
        if filled {
            color.setFill()
            path.fill()
        } else {
            color.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}
