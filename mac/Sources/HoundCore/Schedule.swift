import Foundation

/// schedule.jsonc 顶层结构，与 docs/format.md 一一对应。
public struct Schedule: Codable, Equatable {
    public var formatVersion: Int
    public var meta: Meta
    /// key 为时间表 id（如 "regular"），value 为该套作息。
    public var timeLayouts: [String: TimeLayout]
    public var subjects: [String: Subject]
    /// key 为 "mon"..."sun"；第二层 key 为时间点 id，每格为周次规则数组。
    public var grid: [String: [String: [Rule]]]

    public struct Meta: Codable, Equatable {
        public var name: String
        /// "YYYY-MM-DD"，第 1 周第 1 天。
        public var semesterStart: String
        /// 默认时间表 id，必须存在于 timeLayouts。
        public var defaultTimeLayout: String
    }

    public struct TimeLayout: Codable, Equatable {
        public var name: String
        /// 按 start 升序排列的时间点。
        public var entries: [TimeEntry]
    }

    public struct TimeEntry: Codable, Equatable {
        public var id: String
        public var name: String
        public var type: TimeEntryType
        /// "HH:MM"，24 小时制本地时间。
        public var start: String
        public var end: String

        public init(id: String, name: String, type: TimeEntryType, start: String, end: String) {
            self.id = id
            self.name = name
            self.type = type
            self.start = start
            self.end = end
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = try c.decode(String.self, forKey: .name)
            let rawType = try c.decode(String.self, forKey: .type)
            guard let type = Schedule.TimeEntryType(rawValue: rawType) else {
                throw ScheduleError.invalidTimeEntryType(entryId: id, type: rawType)
            }
            self.type = type
            start = try c.decode(String.self, forKey: .start)
            end = try c.decode(String.self, forKey: .end)
        }
    }

    /// 时间点类型：只有上课节次与休息时段。
    public enum TimeEntryType: String, Codable, Equatable {
        case `class`
        case `break`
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
    case missingDefaultTimeLayout(String)
    case duplicateTimeEntryId(layoutId: String, entryId: String)
    case invalidTimeEntryType(entryId: String, type: String)
    case invalidTimeFormat(layoutId: String, entryId: String, value: String)
    case invalidTimeRange(layoutId: String, entryId: String)
    case timeEntriesNotSorted(layoutId: String, entryId: String)
}

/// 先读取版本号再按 v2 解码，避免把 v1 或混合结构当作 v2 解析。
private struct FormatVersionProbe: Decodable {
    var formatVersion: Int
}

/// 解析 schedule.jsonc 文本。
public func parseSchedule(jsonc: String) throws -> Schedule {
    let json = try stripJsoncComments(jsonc)
    let data = Data(json.utf8)

    let version = try JSONDecoder().decode(FormatVersionProbe.self, from: data).formatVersion
    guard version == 2 else {
        throw ScheduleError.unsupportedFormatVersion(version)
    }

    let schedule = try JSONDecoder().decode(Schedule.self, from: data)
    try validate(schedule)
    return schedule
}

/// 结构解码之外的语义校验。
private func validate(_ schedule: Schedule) throws {
    guard schedule.timeLayouts[schedule.meta.defaultTimeLayout] != nil else {
        throw ScheduleError.missingDefaultTimeLayout(schedule.meta.defaultTimeLayout)
    }

    for (layoutId, layout) in schedule.timeLayouts {
        var seenIds = Set<String>()
        var previousStart: Int?

        for entry in layout.entries {
            guard seenIds.insert(entry.id).inserted else {
                throw ScheduleError.duplicateTimeEntryId(layoutId: layoutId, entryId: entry.id)
            }

            guard let start = minutesOfDay(entry.start) else {
                throw ScheduleError.invalidTimeFormat(layoutId: layoutId, entryId: entry.id,
                                                      value: entry.start)
            }
            guard let end = minutesOfDay(entry.end) else {
                throw ScheduleError.invalidTimeFormat(layoutId: layoutId, entryId: entry.id,
                                                      value: entry.end)
            }
            guard start < end else {
                throw ScheduleError.invalidTimeRange(layoutId: layoutId, entryId: entry.id)
            }
            if let previousStart, start < previousStart {
                throw ScheduleError.timeEntriesNotSorted(layoutId: layoutId, entryId: entry.id)
            }
            previousStart = start
        }
    }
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
