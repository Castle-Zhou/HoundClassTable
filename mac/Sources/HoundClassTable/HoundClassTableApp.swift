import HoundCore
import SwiftUI

@main
struct HoundClassTableApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    private var scheduleName: String {
        // 占位实现：直接读仓库内的 fixture。GUI 编辑器与 bundle 资源后续迭代再做。
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // HoundClassTable/
            .deletingLastPathComponent() // Sources/
            .deletingLastPathComponent() // mac/
            .deletingLastPathComponent() // 仓库根
            .appending(path: "shared/fixtures/high-school.schedule.jsonc")
        guard let text = try? String(contentsOf: fixture, encoding: .utf8),
              let schedule = try? parseSchedule(jsonc: text) else {
            return "（未能加载课表）"
        }
        return schedule.meta.name
    }

    var body: some View {
        VStack(spacing: 8) {
            Text("HoundClassTable")
                .font(.title)
            Text(scheduleName)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(minWidth: 320)
    }
}
