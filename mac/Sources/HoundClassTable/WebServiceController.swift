import AppKit
import Combine
import Foundation
import HoundCore
import HoundWeb

/// 内嵌只读 Web 服务：固定监听 127.0.0.1:8787，托管 `shared/web` 构建产物并提供
/// `/api/schedule`、`/api/now`、`/api/health`。每次请求读取当前内存课表，
/// 保存或外部改动重载后无需重启服务。
@MainActor
final class WebServiceController: ObservableObject, WebDataSource {
    /// 固定端口；被占用时状态变为 `.failed`，不自动换端口。
    static let port: UInt16 = 8787
    static let baseURL = URL(string: "http://127.0.0.1:8787/")!

    @Published private(set) var state: WebServerState = .idle

    private let model: AppModel
    private let webRoot: URL?
    private var server: WebServer?

    var isRunning: Bool { state.isRunning }

    /// 浏览器访问地址；服务未运行时为 nil。
    var browserURL: URL? { isRunning ? Self.baseURL : nil }

    init(model: AppModel) {
        self.model = model
        webRoot = Self.resolveWebRoot()
        // MainActor 类型不能在 deinit 里停服，交给 App 退出通知（在主线程投递）。
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stop()
            }
        }
    }

    // MARK: - 生命周期

    /// 启动服务；重复调用无副作用。
    func start() {
        guard server == nil else { return }

        let server = WebServer(port: Self.port, webRoot: webRoot, dataSource: self)
        server.onStateChange = { [weak self] newState in
            self?.state = newState
        }
        self.server = server
        server.start()
    }

    /// 停止服务并释放监听器；下次 `start()` 会重新创建。
    func stop() {
        server?.stop()
        server = nil
    }

    // MARK: - WebDataSource

    private struct ScheduleSummary: Encodable {
        let id: String
        let name: String
        let semesterStart: String?
        let active: Bool
    }

    func schedulesJSON() -> Data? {
        let activeID = model.activeScheduleID
        let payload = model.scheduleEntries.map { entry in
            ScheduleSummary(
                id: entry.id,
                name: entry.id == activeID ? (model.schedule?.meta.name ?? entry.name) : entry.name,
                semesterStart: entry.semesterStart,
                active: entry.id == activeID
            )
        }
        return try? Self.encode(payload)
    }

    func scheduleJSON() -> Data? {
        scheduleJSON(scheduleID: nil)
    }

    func scheduleJSON(scheduleID: String?) -> Data? {
        guard let schedule = model.scheduleForViewing(id: scheduleID) else { return nil }
        return try? Self.encode(schedule)
    }

    func nowJSON(at: ScheduleInstant?) throws -> Data? {
        try nowJSON(at: at, scheduleID: nil)
    }

    func nowJSON(at: ScheduleInstant?, scheduleID: String?) throws -> Data? {
        guard let schedule = model.scheduleForViewing(id: scheduleID) else { return nil }
        let instant = at ?? ScheduleInstant(date: Date(), timeZone: .current)
        return try Self.encode(currentAndNext(schedule: schedule, at: instant))
    }

    /// 标准 JSON（非 JSONC）；排序 key 让响应稳定、便于比对。
    private static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    // MARK: - 静态资源根目录

    /// 按优先级返回第一个包含 `index.html` 的目录：
    /// 环境变量 → Bundle.module 预留 → 当前目录相对路径 → 源码路径上溯的仓库根（仅开发期）。
    private static func resolveWebRoot() -> URL? {
        var candidates: [URL] = []

        if let raw = ProcessInfo.processInfo.environment["HOUNDCLASSTABLE_WEB_ROOT"],
           !raw.isEmpty {
            candidates.append(URL(fileURLWithPath: (raw as NSString).expandingTildeInPath,
                                  isDirectory: true))
        }
        // 为后续把 shared/web/dist 打进 App bundle 预留；当前 target 未包含。
        if let bundled = Bundle.module.url(forResource: "web", withExtension: nil) {
            candidates.append(bundled)
        }
        // 打包后的 .app 把 shared/web/dist 拷到 Contents/Resources/web。
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appending(path: "web", directoryHint: .isDirectory))
        }

        let workingDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath,
                                   isDirectory: true)
        candidates.append(workingDirectory.appending(path: "shared/web/dist",
                                                     directoryHint: .isDirectory))
        candidates.append(workingDirectory.deletingLastPathComponent()
            .appending(path: "shared/web/dist", directoryHint: .isDirectory))
        // 仅开发期回退：release 包的 #filePath 指向构建机路径，通常不存在。
        candidates.append(repositoryRoot().appending(path: "shared/web/dist",
                                                     directoryHint: .isDirectory))

        return candidates.first(where: containsIndexHTML)
    }

    /// 本文件位于 `mac/Sources/HoundClassTable/`，上溯 4 层即仓库根。
    private static func repositoryRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 {
            url.deleteLastPathComponent()
        }
        return url
    }

    private static func containsIndexHTML(_ directory: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let path = directory.appending(path: "index.html").path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }
}
