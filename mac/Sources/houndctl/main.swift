import Foundation
import HoundCore

// houndctl — 课表命令行工具
//
// 用法：
//   houndctl now [schedule.jsonc] [--at <ISO时间>]
// 省略文件路径时按 HOUNDCLASSTABLE_FILE > 平台默认路径解析。

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("houndctl: \(message)\n".utf8))
    exit(1)
}

let args = Array(CommandLine.arguments.dropFirst())

guard let command = args.first else {
    fail("用法: houndctl now [schedule.jsonc] [--at <ISO时间>]")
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
    guard rest.count <= 1 else {
        fail("用法: houndctl now [schedule.jsonc] [--at <ISO时间>]")
    }

    let url = resolveScheduleURL(explicit: rest.first)
    guard let text = try? String(contentsOf: url, encoding: .utf8) else {
        fail("无法读取文件: \(url.path)")
    }

    let schedule: Schedule
    do {
        schedule = try parseSchedule(jsonc: text)
    } catch {
        fail("课表解析失败: \(error)")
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

    let result = currentAndNext(schedule: schedule, at: instant)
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
