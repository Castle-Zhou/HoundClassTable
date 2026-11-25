import Foundation

/// 一个本地墙上时刻：年月日 + 时分。课表时间不带时区，因此求值只使用
/// 墙钟分量；`at` 自带的时区偏移决定从绝对时间换算墙钟所用的时区。
public struct ScheduleInstant: Equatable {
    public var year: Int
    public var month: Int
    public var day: Int
    public var hour: Int
    public var minute: Int

    public init(year: Int, month: Int, day: Int, hour: Int, minute: Int) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
    }

    /// 从绝对时间 + 时区换算出墙钟分量。
    public init(date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        self.init(year: c.year ?? 0, month: c.month ?? 0, day: c.day ?? 0,
                  hour: c.hour ?? 0, minute: c.minute ?? 0)
    }

    /// 解析 ISO 8601（如 "2025-09-01T08:25:00+08:00"），用字符串自带的
    /// 时区偏移换算墙钟分量，与运行机器时区无关。
    public init?(iso8601 string: String) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = formatter.date(from: string)
        if date == nil {
            formatter.formatOptions = [.withInternetDateTime]
            date = formatter.date(from: string)
        }
        guard let date else { return nil }

        // ISO8601DateFormatter 只返回绝对时间，偏移量需从字符串取回
        var timeZone = TimeZone(secondsFromGMT: 0)
        if let match = string.range(of: #"([+-])(\d{2}):?(\d{2})$"#, options: .regularExpression) {
            let s = string[match]
            let sign = s.hasPrefix("-") ? -1 : 1
            let digits = s.dropFirst().filter(\.isNumber)
            if digits.count == 4, let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)) {
                timeZone = TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60))
            }
        }
        self.init(date: date, timeZone: timeZone ?? TimeZone(secondsFromGMT: 0)!)
    }

    /// 当天自午夜起的分钟数。
    var minuteOfDay: Int { hour * 60 + minute }

    /// grid 的星期 key（"mon"..."sun"）。
    public var weekdayKey: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let date = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        switch calendar.component(.weekday, from: date) {
        case 1: return "sun"
        case 2: return "mon"
        case 3: return "tue"
        case 4: return "wed"
        case 5: return "thu"
        case 6: return "fri"
        default: return "sat"
        }
    }
}

/// 一节命中规则的课。
public struct ClassEntry: Codable, Equatable {
    /// 节次，从 1 开始。
    public var slot: Int
    /// 科目 id（subjects 字典的 key）。
    public var subject: String
    /// 解析后的教室：规则 location 优先，其次科目默认，否则 null。
    public var location: String?

    public init(slot: Int, subject: String, location: String?) {
        self.slot = slot
        self.subject = subject
        self.location = location
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(slot, forKey: .slot)
        try c.encode(subject, forKey: .subject)
        try c.encode(location, forKey: .location) // 显式输出 null，不缺省
    }
}

/// currentAndNext 的输出。
public struct NowResult: Codable, Equatable {
    public var week: Int
    public var current: ClassEntry?
    public var next: ClassEntry?

    public init(week: Int, current: ClassEntry?, next: ClassEntry?) {
        self.week = week
        self.current = current
        self.next = next
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(week, forKey: .week)
        try c.encode(current, forKey: .current) // 显式输出 null，不缺省
        try c.encode(next, forKey: .next)
    }
}

/// 周次：w = floor((t 的日期 - semesterStart) / 7 天) + 1。
/// t 早于 semesterStart 时一律按第 1 周处理（clamp 到 1）。
public func weekNumber(at instant: ScheduleInstant, semesterStart: String) -> Int {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!

    let parts = semesterStart.split(separator: "-")
    guard parts.count == 3,
          let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
          let start = calendar.date(from: DateComponents(year: y, month: m, day: d)),
          let date = calendar.date(from: DateComponents(
              year: instant.year, month: instant.month, day: instant.day)) else {
        return 1
    }
    let days = calendar.dateComponents([.day], from: start, to: date).day ?? 0
    return max(1, days / 7 + 1)
}

/// 解析 "HH:MM" 为自午夜起的分钟数；格式非法时返回 nil。
public func minutesOfDay(_ hhmm: String) -> Int? {
    let parts = hhmm.split(separator: ":")
    guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
    return h * 60 + m
}

/// 单双周过滤：odd/even 分别匹配奇数/偶数周，其他值（含 nil）不限制。
public func parityMatches(_ parity: String?, week: Int) -> Bool {
    switch parity {
    case "odd": return week % 2 == 1
    case "even": return week % 2 == 0
    default: return true
    }
}

/// 取某星期某节次在第 `week` 周命中的课。
/// 格子内规则按序取第一条命中；subject 不在字典中按无命中处理。
public func classEntry(schedule: Schedule, dayKey: String, slotIndex: Int, week: Int) -> ClassEntry? {
    let cells = schedule.grid[dayKey] ?? []
    guard slotIndex < cells.count else { return nil }
    for rule in cells[slotIndex] {
        guard parseWeeks(rule.weeks).contains(where: { $0.contains(week) }),
              parityMatches(rule.weekParity, week: week),
              let subject = schedule.subjects[rule.subject] else { continue }
        return ClassEntry(slot: slotIndex + 1, subject: rule.subject,
                          location: rule.location ?? subject.location)
    }
    return nil
}

/// 按 docs/format.md 的判定语义求值某时刻的周次、当前课、下一课：
/// 起点闭终点开、规则按序取第一条命中、下一课不跨天、location 覆盖链。
public func currentAndNext(schedule: Schedule, at instant: ScheduleInstant) -> NowResult {
    let week = weekNumber(at: instant, semesterStart: schedule.meta.semesterStart)
    let t = instant.minuteOfDay

    // 当前节次：start <= t < end（起点闭、终点开）
    var current: ClassEntry?
    for (i, slot) in schedule.timeSlots.enumerated() {
        guard let start = minutesOfDay(slot.start), let end = minutesOfDay(slot.end) else { continue }
        if start <= t, t < end {
            current = classEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                 slotIndex: i, week: week)
            break
        }
    }

    // 下一课：今天当前时刻之后（start > t 自动排除当前节次）第一个有命中规则的格子，不跨天
    var next: ClassEntry?
    for (i, slot) in schedule.timeSlots.enumerated() {
        guard let start = minutesOfDay(slot.start), start > t else { continue }
        if let hit = classEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                slotIndex: i, week: week) {
            next = hit
            break
        }
    }

    return NowResult(week: week, current: current, next: next)
}
