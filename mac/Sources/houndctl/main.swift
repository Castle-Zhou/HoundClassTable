import Foundation
import HoundCore

// houndctl — 课表命令行工具
//
// 用法：
//   houndctl now [schedule.jsonc] [--at <ISO时间>] [--layout <时间表id>]
// 省略文件路径时按 HOUNDCLASSTABLE_FILE > 平台默认路径解析。
// 省略 --layout 时使用课表的 meta.defaultTimeLayout。

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("houndctl: \(message)\n".utf8))
    exit(1)
}

let usage = "用法: houndctl now [schedule.jsonc] [--at <ISO时间>] [--layout <时间表id>]"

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

default:
    fail("未知命令: \(command)")
}
