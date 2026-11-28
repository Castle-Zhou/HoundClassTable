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
    /// 当前物理时间点 id（grid 的 key），不是连堂起点。
    public var slot: String
    /// 当前生效时间表中该 entry 的显示名。
    public var slotName: String
    /// 连堂块起点 id；非连堂时等于 slot。
    public var blockStart: String
    /// 该规则覆盖的连续 class 时间点数；非连堂时为 1。
    public var span: Int
    /// 科目 id（subjects 字典的 key）。
    public var subject: String
    /// 解析后的教室：规则 location 优先，其次科目默认，否则 null。
    public var location: String?

    public init(slot: String, slotName: String, blockStart: String, span: Int,
                subject: String, location: String?) {
        self.slot = slot
        self.slotName = slotName
        self.blockStart = blockStart
        self.span = span
        self.subject = subject
        self.location = location
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(slot, forKey: .slot)
        try c.encode(slotName, forKey: .slotName)
        try c.encode(blockStart, forKey: .blockStart)
        try c.encode(span, forKey: .span)
        try c.encode(subject, forKey: .subject)
        try c.encode(location, forKey: .location) // 显式输出 null，不缺省
    }
}

/// 当前所在的休息时段（午餐、课间操等）。
public struct BreakEntry: Codable, Equatable {
    public var id: String
    public var name: String
    public var start: String
    public var end: String

    public init(id: String, name: String, start: String, end: String) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(start, forKey: .start)
        try c.encode(end, forKey: .end)
    }
}

/// currentAndNext 的输出。
public struct NowResult: Codable, Equatable {
    public var week: Int
    public var current: ClassEntry?
    public var currentBreak: BreakEntry?
    public var next: ClassEntry?

    public init(week: Int, current: ClassEntry?, currentBreak: BreakEntry?, next: ClassEntry?) {
        self.week = week
        self.current = current
        self.currentBreak = currentBreak
        self.next = next
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(week, forKey: .week)
        try c.encode(current, forKey: .current) // 显式输出 null，不缺省
        try c.encode(currentBreak, forKey: .currentBreak)
        try c.encode(next, forKey: .next)
    }
}

/// 周次：第 1 周是包含 semesterStart 的那一周（周一起算），
/// `w = floor((t 的日期 - 第1周周一) / 7 天) + 1`。
/// t 早于第 1 周周一时一律按第 1 周处理（clamp 到 1）。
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

    // Calendar.weekday：1 = 周日，2 = 周一 … 7 = 周六。
    let weekday = calendar.component(.weekday, from: start)
    let offsetToMonday = (weekday + 5) % 7
    guard let weekOneMonday = calendar.date(byAdding: .day, value: -offsetToMonday,
                                            to: start) else {
        return 1
    }
    let days = calendar.dateComponents([.day], from: weekOneMonday, to: date).day ?? 0
    return max(1, days / 7 + 1)
}

/// 解析 "HH:MM" 为自午夜起的分钟数；格式非法时返回 nil。
public func minutesOfDay(_ hhmm: String) -> Int? {
    let parts = hhmm.split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2,
          parts[0].count == 2, parts[1].count == 2,
          let h = Int(parts[0]), let m = Int(parts[1]),
          (0 ... 23).contains(h), (0 ... 59).contains(m) else { return nil }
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

/// 规则在给定周次是否命中：weeks 区间 + 单双周过滤。
private func ruleMatches(_ rule: Schedule.Rule, week: Int) -> Bool {
    parseWeeks(rule.weeks).contains(where: { $0.contains(week) })
        && parityMatches(rule.weekParity, week: week)
}

/// 当天使用的时间表 id：按数组顺序取 `dayLayouts[dayKey]` 中第一条命中 `week`
/// 的规则；该天未配置或没有规则命中时返回 `meta.defaultTimeLayout`。
/// 调用方显式指定时间表时不应调用本函数，显式选择优先于 dayLayouts。
public func layoutId(schedule: Schedule, dayKey: String, week: Int) -> String {
    for rule in schedule.dayLayouts[dayKey] ?? [] {
        let matchesWeek = parseWeeks(rule.weeks).contains(where: { $0.contains(week) })
        guard matchesWeek, parityMatches(rule.weekParity, week: week) else { continue }
        return rule.layout
    }
    return schedule.meta.defaultTimeLayout
}

/// 当前时间表中按 entries 顺序排列的 class 时间点。
private func classEntries(in layout: Schedule.TimeLayout) -> [Schedule.TimeEntry] {
    layout.entries.filter { $0.type == .`class` }
}

/// 覆盖解析：求某天某 class 时间点在第 `week` 周的课程与连堂信息。
///
/// 先在 X 之前的 class 时间点中由近到远找锚点：锚点有命中当周且 span 覆盖 X 的规则时，
/// 该规则优先于 X 自己的规则；找不到时再按数组顺序取 X 自己第一条命中的规则。
/// `slotName` 取自 `layoutId` 指定的时间表，缺省为 `meta.defaultTimeLayout`。
public func resolveEntry(schedule: Schedule, dayKey: String, slotId: String, week: Int,
                         layoutId: String? = nil) -> ClassEntry? {
    let selectedLayoutId = layoutId ?? schedule.meta.defaultTimeLayout
    guard let layout = schedule.timeLayouts[selectedLayoutId] else { return nil }
    let entries = classEntries(in: layout)
    guard let x = entries.firstIndex(where: { $0.id == slotId }) else { return nil }
    let target = entries[x]

    // 更早的锚点：离 X 越近优先级越高；span = 1 的规则覆盖不到别的点
    if x > 0 {
        for anchorIndex in stride(from: x - 1, through: 0, by: -1) {
            let anchor = entries[anchorIndex]
            let distance = x - anchorIndex
            for rule in schedule.grid[dayKey]?[anchor.id] ?? [] {
                guard ruleMatches(rule, week: week),
                      rule.effectiveSpan > distance,
                      let subject = schedule.subjects[rule.subject] else { continue }
                return ClassEntry(slot: slotId, slotName: target.name,
                                  blockStart: anchor.id, span: rule.effectiveSpan,
                                  subject: rule.subject,
                                  location: rule.location ?? subject.location)
            }
        }
    }

    // X 自己的规则：span 规则未命中的周次由这里生效
    for rule in schedule.grid[dayKey]?[slotId] ?? [] {
        guard ruleMatches(rule, week: week),
              let subject = schedule.subjects[rule.subject] else { continue }
        return ClassEntry(slot: slotId, slotName: target.name,
                          blockStart: slotId, span: rule.effectiveSpan,
                          subject: rule.subject, location: rule.location ?? subject.location)
    }
    return nil
}

/// 按 docs/format.md 的判定语义求值某时刻的周次、当前课、当前休息时段与下一课：
/// 起点闭终点开、覆盖解析、下一课跳过当前连堂块且不跨天、location 覆盖链。
/// `layoutId` 显式选择优先；缺省时按星期与周次查 `dayLayouts`，未命中再用
/// `meta.defaultTimeLayout`。
public func currentAndNext(schedule: Schedule, at instant: ScheduleInstant,
                           layoutId requestedLayoutId: String? = nil) -> NowResult {
    let week = weekNumber(at: instant, semesterStart: schedule.meta.semesterStart)
    let t = instant.minuteOfDay
    let selectedLayoutId = requestedLayoutId
        ?? layoutId(schedule: schedule, dayKey: instant.weekdayKey, week: week)

    guard let layout = schedule.timeLayouts[selectedLayoutId] else {
        return NowResult(week: week, current: nil, currentBreak: nil, next: nil)
    }

    let entries = classEntries(in: layout)

    // 当前时段：按 entries 顺序取第一个 start <= t < end 的项（起点闭、终点开）
    var current: ClassEntry?
    var currentBreak: BreakEntry?
    for entry in layout.entries {
        guard let start = minutesOfDay(entry.start), let end = minutesOfDay(entry.end),
              start <= t, t < end else { continue }
        switch entry.type {
        case .`break`:
            currentBreak = BreakEntry(id: entry.id, name: entry.name,
                                      start: entry.start, end: entry.end)
        case .`class`:
            current = resolveEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                   slotId: entry.id, week: week, layoutId: selectedLayoutId)
        }
        break
    }

    // 下一课：从当前连堂块末尾之后（无当前课时从 t 之后）按顺序找第一个命中课程，
    // break 跳过，不跨天
    var next: ClassEntry?
    if let current, let currentIndex = entries.firstIndex(where: { $0.id == current.slot }) {
        let blockStartIndex = entries.firstIndex(where: { $0.id == current.blockStart })
            ?? currentIndex
        let blockEnd = min(blockStartIndex + max(current.span, 1), entries.count)
        let searchStart = max(currentIndex + 1, blockEnd)
        if searchStart < entries.count {
            for entry in entries[searchStart...] {
                if let hit = resolveEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                          slotId: entry.id, week: week,
                                          layoutId: selectedLayoutId) {
                    next = hit
                    break
                }
            }
        }
    } else {
        for entry in entries {
            guard let start = minutesOfDay(entry.start), start > t else { continue }
            if let hit = resolveEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                      slotId: entry.id, week: week,
                                      layoutId: selectedLayoutId) {
                next = hit
                break
            }
        }
    }

    return NowResult(week: week, current: current, currentBreak: currentBreak, next: next)
}
