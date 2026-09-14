import Foundation

/// schedule.jsonc 顶层结构，与 docs/format.md 一一对应。
public struct Schedule: Codable, Equatable {
    public var formatVersion: Int
    public var meta: Meta
    public var timeSlots: [TimeSlot]
    public var subjects: [String: Subject]
    /// key 为 "mon"..."sun"；value 索引对应 timeSlots 节次，每格为周次规则数组。
    public var grid: [String: [[Rule]]]

    public struct Meta: Codable, Equatable {
        public var name: String
        /// "YYYY-MM-DD"，第 1 周第 1 天。
        public var semesterStart: String
    }

    public struct TimeSlot: Codable, Equatable {
        public var name: String
        /// "HH:MM"，24 小时制本地时间。
        public var start: String
        public var end: String
    }

    public struct Subject: Codable, Equatable {
        public var name: String
        public var color: String
        public var teacher: String?
        /// 科目默认教室，可被规则的 location 覆盖。
        public var location: String?
    }

    public struct Rule: Codable, Equatable {
        /// 逗号分隔的周次与闭区间，如 "1-8,10,12-16"。
        public var weeks: String
        /// "odd" | "even"，省略 = 不限制单双周。
        public var weekParity: String?
        public var subject: String
        /// 覆盖科目默认教室。
        public var location: String?
    }
}

public enum ScheduleError: Error, Equatable {
    case unsupportedFormatVersion(Int)
}

/// 解析 schedule.jsonc 文本。
public func parseSchedule(jsonc: String) throws -> Schedule {
    let json = try stripJsoncComments(jsonc)
    let schedule = try JSONDecoder().decode(Schedule.self, from: Data(json.utf8))
    guard schedule.formatVersion == 1 else {
        throw ScheduleError.unsupportedFormatVersion(schedule.formatVersion)
    }
    return schedule
}

/// 解析 weeks 字符串（如 "1-8,10"）为闭区间列表，单个数字视为 N...N。
public func parseWeeks(_ spec: String) -> [ClosedRange<Int>] {
    spec.split(separator: ",").compactMap { part in
        let bounds = part.split(separator: "-", maxSplits: 1)
        switch bounds.count {
        case 1:
            guard let n = Int(bounds[0].trimmingCharacters(in: .whitespaces)) else { return nil }
            return n...n
        case 2:
            guard let lo = Int(bounds[0].trimmingCharacters(in: .whitespaces)),
                  let hi = Int(bounds[1].trimmingCharacters(in: .whitespaces)),
                  lo <= hi else { return nil }
            return lo...hi
        default:
            return nil
        }
    }
}
