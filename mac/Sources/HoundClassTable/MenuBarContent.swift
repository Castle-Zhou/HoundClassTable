import HoundCore
import SwiftUI

/// 菜单栏下拉内容：今日课程与常用操作。
struct MenuBarContent: View {
    @ObservedObject var model: AppModel
    @ObservedObject var bar: BarPanelController

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let error = model.loadError {
            Text(error)
        }

        Section("今天 · 第 \(model.now?.week ?? 1) 周") {
            if model.todayEntries.isEmpty {
                Text("今天没有课")
            } else {
                ForEach(model.todayEntries) { item in
                    HStack {
                        Text("\(item.timeEntry.start)  \(model.subject(for: item.entry)?.name ?? item.entry.subject)")
                        if item.entry.span > 1 {
                            Text(model.blockTitle(for: item.entry))
                                .foregroundStyle(.secondary)
                        }
                        if item.entry.slot == model.now?.current?.slot {
                            Text("正在上")
                        }
                        if let location = item.entry.location, !location.isEmpty {
                            Text("· \(location)")
                        }
                    }
                }
            }
        }

        Divider()

        Button("显示主窗口") {
            openMainWindow()
        }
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

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }
}
