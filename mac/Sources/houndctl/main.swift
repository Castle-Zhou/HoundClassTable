import Foundation
import HoundCore

// houndctl — 课表命令行工具
//
// 用法：
//   houndctl now [schedule.jsonc] [--at <ISO时间>] [--layout <时间表id>]
//   houndctl sync [schedule.jsonc] [--settings <sync.jsonc>] [--upload|--download] [--json]
// 省略文件路径时按 HOUNDCLASSTABLE_FILE > 平台默认路径解析。
// 省略 --layout 时使用课表的 meta.defaultTimeLayout。
// 同步密码优先取系统钥匙串，其次取 HOUNDCLASSTABLE_WEBDAV_PASSWORD。

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("houndctl: \(message)\n".utf8))
    exit(1)
}

/// 同步 CLI 在等待异步任务时阻塞主线程，结果用加锁盒子跨线程传递。
final class SyncResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Result<SyncResult, Error>?

    func store(_ result: Result<SyncResult, Error>) {
        lock.lock()
        value = result
        lock.unlock()
    }

    func take() -> Result<SyncResult, Error>? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

let usage = """
用法:
  houndctl now [schedule.jsonc] [--at <ISO时间>] [--layout <时间表id>]
  houndctl sync [schedule.jsonc] [--settings <sync.jsonc>] [--upload|--download] [--json]
"""

let args = Array(CommandLine.arguments.dropFirst())

guard let command = args.first else {
    fail(usage)
}

switch command {
case "now":
    var rest = Array(args.dropFirst())
    var atString: String?
    if let flagIndex = rest.firstIndex(of: "--at") {
        guard rest.indices.contains(flagIndex + 1) else {
            fail("--at 需要 ISO 8601 时间参数")
        }
        atString = rest[flagIndex + 1]
        rest.removeSubrange(flagIndex ... flagIndex + 1)
    }
    var layoutId: String?
    if let flagIndex = rest.firstIndex(of: "--layout") {
        guard rest.indices.contains(flagIndex + 1) else {
            fail("--layout 需要时间表 id 参数")
        }
        layoutId = rest[flagIndex + 1]
        rest.removeSubrange(flagIndex ... flagIndex + 1)
    }
    guard rest.count <= 1 else {
        fail(usage)
    }

    let url = resolveScheduleURL(explicit: rest.first)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
        fail("无法读取文件: \(url.path)")
    }

    let schedule: Schedule
    do {
        schedule = try parseSchedule(jsonc: text)
    } catch {
        fail("课表解析失败: \(error.localizedDescription)")
    }

    if let layoutId, schedule.timeLayouts[layoutId] == nil {
        fail("未知时间表: \(layoutId)")
    }

    let instant: ScheduleInstant
    if let atString {
        guard let parsed = ScheduleInstant(iso8601: atString) else {
            fail("无法解析时间: \(atString)")
        }
        instant = parsed
    } else {
        instant = ScheduleInstant(date: Date(), timeZone: .current)
    }

    let result = currentAndNext(schedule: schedule, at: instant, layoutId: layoutId)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(result),
          let json = String(data: data, encoding: .utf8) else {
        fail("结果编码失败")
    }
    print(json)

case "sync":
    var rest = Array(args.dropFirst())
    var settingsPath: String?
    var force = SyncForce.none
    var jsonOutput = false

    if let flagIndex = rest.firstIndex(of: "--settings") {
        guard rest.indices.contains(flagIndex + 1) else {
            fail("--settings 需要配置文件路径")
        }
        settingsPath = rest[flagIndex + 1]
        rest.removeSubrange(flagIndex ... flagIndex + 1)
    }
    if let flagIndex = rest.firstIndex(of: "--upload") {
        guard force == .none else { fail("--upload 与 --download 不能同时使用") }
        force = .upload
        rest.remove(at: flagIndex)
    }
    if let flagIndex = rest.firstIndex(of: "--download") {
        guard force == .none else { fail("--upload 与 --download 不能同时使用") }
        force = .download
        rest.remove(at: flagIndex)
    }
    if let flagIndex = rest.firstIndex(of: "--json") {
        jsonOutput = true
        rest.remove(at: flagIndex)
    }
    guard rest.count <= 1 else {
        fail(usage)
    }

    let scheduleURL = resolveScheduleURL(explicit: rest.first)
    let settingsURL = resolveSyncSettingsURL(scheduleURL: scheduleURL,
                                             explicit: settingsPath)
    let service = ScheduleSyncService(
        scheduleStore: ScheduleFileStore(url: scheduleURL),
        settingsStore: SyncSettingsStore(url: settingsURL)
    )

    let semaphore = DispatchSemaphore(value: 0)
    let box = SyncResultBox()
    Task.detached {
        do {
            box.store(.success(try await service.sync(force: force)))
        } catch {
            box.store(.failure(error))
        }
        semaphore.signal()
    }
    semaphore.wait()

    switch box.take() {
    case .success(let result):
        if jsonOutput {
            let payload = ["outcome": result.outcome.rawValue, "hash": result.hash]
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(payload),
               let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        } else {
            switch result.outcome {
            case .noop: print("已是最新")
            case .uploaded: print("已上传")
            case .downloaded: print("已下载")
            }
        }
    case .failure(let error):
        if let syncError = error as? SyncError, syncError == .conflict {
            fail("同步冲突：本地与远端都已修改，使用 --upload 或 --download 指定方向")
        }
        fail(error.localizedDescription)
    case .none:
        fail("同步未返回结果")
    }

default:
    fail("未知命令: \(command)")
}
