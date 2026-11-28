import Foundation

/// schedule.jsonc 顶层结构，与 docs/format.md 一一对应。
public struct Schedule: Codable, Equatable {
    public var formatVersion: Int
    public var meta: Meta
    /// key 为时间表 id（如 "regular"），value 为该套作息。
    public var timeLayouts: [String: TimeLayout]
    /// 按星期配置的时间表规则：key 为 "mon"..."sun"，value 为按顺序匹配的规则数组。
    /// 省略或未命中时使用 `meta.defaultTimeLayout`。
    public var dayLayouts: [String: [DayLayoutRule]]
    public var subjects: [String: Subject]
    /// key 为 "mon"..."sun"；第二层 key 为时间点 id，每格为周次规则数组。
    public var grid: [String: [String: [Rule]]]

    public init(formatVersion: Int = 2, meta: Meta,
                timeLayouts: [String: TimeLayout],
                dayLayouts: [String: [DayLayoutRule]] = [:],
                subjects: [String: Subject],
                grid: [String: [String: [Rule]]]) {
        self.formatVersion = formatVersion
        self.meta = meta
        self.timeLayouts = timeLayouts
        self.dayLayouts = dayLayouts
        self.subjects = subjects
        self.grid = grid
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, meta, timeLayouts, dayLayouts, subjects, grid
    }

    /// `dayLayouts` 是可省略字段，缺失时按空字典解析；其余字段仍要求存在。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try c.decode(Int.self, forKey: .formatVersion)
        meta = try c.decode(Meta.self, forKey: .meta)
        timeLayouts = try c.decode([String: TimeLayout].self, forKey: .timeLayouts)
        dayLayouts = try c.decodeIfPresent([String: [DayLayoutRule]].self,
                                           forKey: .dayLayouts) ?? [:]
        subjects = try c.decode([String: Subject].self, forKey: .subjects)
        grid = try c.decode([String: [String: [Rule]]].self, forKey: .grid)
    }

    /// 空 `dayLayouts` 不写出，保持「省略 = 使用默认时间表」的等价关系。
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(formatVersion, forKey: .formatVersion)
        try c.encode(meta, forKey: .meta)
        try c.encode(timeLayouts, forKey: .timeLayouts)
        if !dayLayouts.isEmpty {
            try c.encode(dayLayouts, forKey: .dayLayouts)
        }
        try c.encode(subjects, forKey: .subjects)
        try c.encode(grid, forKey: .grid)
    }

    public struct Meta: Codable, Equatable {
        public var name: String
        /// "YYYY-MM-DD"，学期第一周内的一天（不必是周一）。
        public var semesterStart: String
        /// 默认时间表 id，必须存在于 timeLayouts。
        public var defaultTimeLayout: String

        public init(name: String, semesterStart: String, defaultTimeLayout: String) {
            self.name = name
            self.semesterStart = semesterStart
            self.defaultTimeLayout = defaultTimeLayout
        }
    }

    public struct TimeLayout: Codable, Equatable {
        public var name: String
        /// 按 start 升序排列的时间点。
        public var entries: [TimeEntry]

        public init(name: String, entries: [TimeEntry]) {
            self.name = name
            self.entries = entries
        }
    }

    public struct TimeEntry: Codable, Equatable {
        public var id: String
        public var name: String
        public var type: TimeEntryType
        /// "HH:MM"，24 小时制本地时间。
        public var start: String
        public var end: String
        /// 仅对 break 有意义：默认 true（打断连堂）；false 表示允许连堂跨过的普通短课间。
        public var interruptsSpan: Bool?

        public init(id: String, name: String, type: TimeEntryType, start: String, end: String,
                    interruptsSpan: Bool? = nil) {
            self.id = id
            self.name = name
            self.type = type
            self.start = start
            self.end = end
            self.interruptsSpan = interruptsSpan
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
            interruptsSpan = try c.decodeIfPresent(Bool.self, forKey: .interruptsSpan)
        }
    }

    /// 时间点类型：只有上课节次与休息时段。
    public enum TimeEntryType: String, Codable, Equatable {
        case `class`
        case `break`
    }

    public struct Subject: Codable, Equatable {
        public var name: String
        /// 可选简称；省略时由 UI 自行缩写。
        public var shortName: String?
        public var color: String
        public var teacher: String?
        /// 科目默认教室，可被规则的 location 覆盖。
        public var location: String?

        public init(name: String, color: String, teacher: String? = nil, location: String? = nil,
                    shortName: String? = nil) {
            self.name = name
            self.color = color
            self.teacher = teacher
            self.location = location
            self.shortName = shortName
        }
    }

    public struct Rule: Codable, Equatable {
        /// 逗号分隔的周次与闭区间，如 "1-8,10,12-16"。
        public var weeks: String
        /// "odd" | "even"，省略 = 不限制单双周。
        public var weekParity: String?
        public var subject: String
        /// 覆盖科目默认教室。
        public var location: String?
        /// 从锚点起连续覆盖的 class 时间点数，默认 1。
        public var span: Int?

        public init(weeks: String, weekParity: String? = nil, subject: String,
                    location: String? = nil, span: Int? = nil) {
            self.weeks = weeks
            self.weekParity = weekParity
            self.subject = subject
            self.location = location
            self.span = span
        }

        /// 有效跨度：省略 span 时按 1 处理。
        public var effectiveSpan: Int { span ?? 1 }
    }

    /// 某一天的一条时间表选择规则：命中 weeks 与 weekParity 时使用其 layout。
    public struct DayLayoutRule: Codable, Equatable {
        /// 逗号分隔的周次与闭区间，语法与 `Rule.weeks` 相同。
        public var weeks: String
        /// "odd" | "even"，省略 = 不限制单双周。
        public var weekParity: String?
        /// 必须是 `timeLayouts` 的 key。
        public var layout: String

        public init(weeks: String, weekParity: String? = nil, layout: String) {
            self.weeks = weeks
            self.weekParity = weekParity
            self.layout = layout
        }
    }
}

public enum ScheduleError: Error, Equatable, LocalizedError {
    case unsupportedFormatVersion(Int)
    case missingDefaultTimeLayout(String)
    case invalidDayLayoutDayKey(String)
    case invalidDayLayoutWeeks(dayKey: String, weeks: String)
    case invalidDayLayoutWeekParity(dayKey: String, weekParity: String)
    case missingDayLayoutLayout(dayKey: String, layoutId: String)
    case duplicateTimeEntryId(layoutId: String, entryId: String)
    case invalidTimeEntryType(entryId: String, type: String)
    case invalidTimeFormat(layoutId: String, entryId: String, value: String)
    case invalidTimeRange(layoutId: String, entryId: String)
    case timeEntriesNotSorted(layoutId: String, entryId: String)
    case invalidSpanValue(dayKey: String, slotId: String, span: Int)
    case spanAnchorMissing(dayKey: String, slotId: String, layoutId: String)
    case spanAnchorNotClass(dayKey: String, slotId: String, layoutId: String)
    case insufficientClassEntriesForSpan(dayKey: String, slotId: String, layoutId: String,
                                         span: Int, available: Int)
    case spanCrossesInterruptingBreak(dayKey: String, slotId: String, layoutId: String,
                                      breakId: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormatVersion(let version):
            return "不支持的 formatVersion: \(version)（仅支持 2）"
        case .missingDefaultTimeLayout(let layoutId):
            return "meta.defaultTimeLayout 指向不存在的时间表: \(layoutId)"
        case .invalidDayLayoutDayKey(let dayKey):
            return "dayLayouts 的星期 key 非法: \(dayKey)（应为 mon...sun）"
        case .invalidDayLayoutWeeks(let dayKey, let weeks):
            return "dayLayouts.\(dayKey) 的 weeks 格式非法: \(weeks)"
        case .invalidDayLayoutWeekParity(let dayKey, let weekParity):
            return "dayLayouts.\(dayKey) 的 weekParity 非法: \(weekParity)（应为 odd/even）"
        case .missingDayLayoutLayout(let dayKey, let layoutId):
            return "dayLayouts.\(dayKey) 引用了不存在的时间表: \(layoutId)"
        case .duplicateTimeEntryId(let layoutId, let entryId):
            return "时间表 \(layoutId) 中时间点 id 重复: \(entryId)"
        case .invalidTimeEntryType(let entryId, let type):
            return "时间点 \(entryId) 的 type 非法: \(type)"
        case .invalidTimeFormat(let layoutId, let entryId, let value):
            return "时间表 \(layoutId) 的时间点 \(entryId) 时间格式非法: \(value)"
        case .invalidTimeRange(let layoutId, let entryId):
            return "时间表 \(layoutId) 的时间点 \(entryId) 起点不早于终点"
        case .timeEntriesNotSorted(let layoutId, let entryId):
            return "时间表 \(layoutId) 的 entries 未按 start 升序排列（\(entryId)）"
        case .invalidSpanValue(let dayKey, let slotId, let span):
            return "grid.\(dayKey).\(slotId) 的 span 必须是 >= 1 的整数: \(span)"
        case .spanAnchorMissing(let dayKey, let slotId, let layoutId):
            return "grid.\(dayKey).\(slotId) 声明了连堂，但时间表 \(layoutId) 中不存在该锚点"
        case .spanAnchorNotClass(let dayKey, let slotId, let layoutId):
            return "grid.\(dayKey).\(slotId) 声明了连堂，但时间表 \(layoutId) 中该锚点不是 class"
        case .insufficientClassEntriesForSpan(let dayKey, let slotId, let layoutId,
                                             let span, let available):
            return "grid.\(dayKey).\(slotId) 的 span: \(span) 在时间表 \(layoutId) 中"
                + "只有 \(available) 个 class 时间点可用"
        case .spanCrossesInterruptingBreak(let dayKey, let slotId, let layoutId, let breakId):
            return "grid.\(dayKey).\(slotId) 的连堂跨度在时间表 \(layoutId) 中"
                + "跨过了打断型 break \(breakId)"
        }
    }
}

/// 编辑操作产生的错误：输入校验失败，或删除仍被引用的科目。
public enum ScheduleEditError: Error, Equatable, LocalizedError {
    case invalidWeeks(String)
    case subjectInUse(id: String, count: Int)
    case invalidSubjectId(String)
    case duplicateSubjectId(String)
    case unknownSubject(String)

    public var errorDescription: String? {
        switch self {
        case .invalidWeeks(let spec):
            return "周次格式非法: \(spec)（应为逗号分隔的正整数或 lo-hi 区间，且 lo <= hi）"
        case .subjectInUse(let id, let count):
            return "科目 \(id) 仍被 \(count) 条课表规则引用，不能删除"
        case .invalidSubjectId(let id):
            return "科目 id 不能为空"
        case .duplicateSubjectId(let id):
            return "科目 id 已存在: \(id)"
        case .unknownSubject(let id):
            return "科目不存在: \(id)"
        }
    }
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

    let schedule = normalizeParsedSchedule(try JSONDecoder().decode(Schedule.self, from: data))
    try validateSchedule(schedule)
    return schedule
}

/// 归一化可省略的默认值与等价写法，保证 parse → serialize → parse 后模型稳定：
/// span == 1 视为 nil；interruptsSpan == true（默认）视为 nil，false 保留；
/// 空简称视为未设置（与省略等价，序列化时也不会输出）；
/// 空规则格子、空星期与空的 dayLayouts 日期视为不存在（与省略等价，序列化时也不会输出）。
private func normalizeParsedSchedule(_ schedule: Schedule) -> Schedule {
    var schedule = schedule

    schedule.dayLayouts = schedule.dayLayouts.filter { !$0.value.isEmpty }

    var subjects: [String: Schedule.Subject] = [:]
    for (subjectId, subject) in schedule.subjects {
        var subject = subject
        if subject.shortName?.isEmpty == true {
            subject.shortName = nil
        }
        subjects[subjectId] = subject
    }
    schedule.subjects = subjects

    var layouts: [String: Schedule.TimeLayout] = [:]
    for (layoutId, layout) in schedule.timeLayouts {
        var entries = layout.entries
        for index in entries.indices where entries[index].interruptsSpan == true {
            entries[index].interruptsSpan = nil
        }
        layouts[layoutId] = Schedule.TimeLayout(name: layout.name, entries: entries)
    }
    schedule.timeLayouts = layouts

    var grid: [String: [String: [Schedule.Rule]]] = [:]
    for (dayKey, cells) in schedule.grid {
        var normalizedCells: [String: [Schedule.Rule]] = [:]
        for (slotId, rules) in cells {
            var normalizedRules = rules
            for index in normalizedRules.indices where normalizedRules[index].span == 1 {
                normalizedRules[index].span = nil
            }
            if !normalizedRules.isEmpty {
                normalizedCells[slotId] = normalizedRules
            }
        }
        if !normalizedCells.isEmpty {
            grid[dayKey] = normalizedCells
        }
    }
    schedule.grid = grid

    return schedule
}

/// 结构解码之外的语义校验。解析时会自动调用；编辑操作应在写回前显式调用。
public func validateSchedule(_ schedule: Schedule) throws {
    guard schedule.timeLayouts[schedule.meta.defaultTimeLayout] != nil else {
        throw ScheduleError.missingDefaultTimeLayout(schedule.meta.defaultTimeLayout)
    }

    try validateDayLayouts(in: schedule)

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

    try validateSpans(in: schedule)
}

/// dayLayouts 校验：星期 key、weeks 语法、weekParity 取值与 layout 引用都必须合法。
/// 校验与规则当前是否命中无关；任一非法即拒绝整个文件。
private func validateDayLayouts(in schedule: Schedule) throws {
    let validDayKeys: Set<String> = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    for dayKey in schedule.dayLayouts.keys.sorted() {
        guard validDayKeys.contains(dayKey) else {
            throw ScheduleError.invalidDayLayoutDayKey(dayKey)
        }

        for rule in schedule.dayLayouts[dayKey] ?? [] {
            guard (try? parseWeeksStrict(rule.weeks)) != nil else {
                throw ScheduleError.invalidDayLayoutWeeks(dayKey: dayKey, weeks: rule.weeks)
            }
            if let parity = rule.weekParity, parity != "odd", parity != "even" {
                throw ScheduleError.invalidDayLayoutWeekParity(dayKey: dayKey, weekParity: parity)
            }
            guard schedule.timeLayouts[rule.layout] != nil else {
                throw ScheduleError.missingDayLayoutLayout(dayKey: dayKey, layoutId: rule.layout)
            }
        }
    }
}

/// 连堂校验：span 必须 >= 1；span > 1 的规则必须在每一套时间表中，
/// 从锚点起都能覆盖足够多且不被打断型 break 隔开的 class 时间点。
private func validateSpans(in schedule: Schedule) throws {
    for (dayKey, cells) in schedule.grid {
        for (slotId, rules) in cells {
            for rule in rules {
                let span = rule.effectiveSpan
                guard span >= 1 else {
                    throw ScheduleError.invalidSpanValue(dayKey: dayKey, slotId: slotId, span: span)
                }
                guard span > 1 else { continue }

                for (layoutId, layout) in schedule.timeLayouts {
                    try validateSpan(dayKey: dayKey, anchorId: slotId, span: span,
                                     layoutId: layoutId, layout: layout)
                }
            }
        }
    }
}

private func validateSpan(dayKey: String, anchorId: String, span: Int,
                          layoutId: String, layout: Schedule.TimeLayout) throws {
    guard let anchorIndex = layout.entries.firstIndex(where: { $0.id == anchorId }) else {
        throw ScheduleError.spanAnchorMissing(dayKey: dayKey, slotId: anchorId, layoutId: layoutId)
    }
    guard layout.entries[anchorIndex].type == .`class` else {
        throw ScheduleError.spanAnchorNotClass(dayKey: dayKey, slotId: anchorId, layoutId: layoutId)
    }

    var coveredClasses = 0
    for entry in layout.entries[anchorIndex...] {
        switch entry.type {
        case .`class`:
            coveredClasses += 1
            if coveredClasses == span { return }
        case .`break`:
            // 尚未数满 span 个 class 之前遇到的打断型 break 都位于连堂范围之内
            guard entry.interruptsSpan == false else {
                throw ScheduleError.spanCrossesInterruptingBreak(
                    dayKey: dayKey, slotId: anchorId, layoutId: layoutId, breakId: entry.id
                )
            }
        }
    }

    throw ScheduleError.insufficientClassEntriesForSpan(
        dayKey: dayKey, slotId: anchorId, layoutId: layoutId, span: span,
        available: coveredClasses
    )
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

/// 严格解析 weeks 字符串：逗号分隔的正整数或 lo-hi 闭区间，且 lo <= hi。
/// 任一非空片段非法时抛 `ScheduleEditError.invalidWeeks`，供编辑器校验输入使用。
public func parseWeeksStrict(_ spec: String) throws -> [ClosedRange<Int>] {
    guard !spec.trimmingCharacters(in: .whitespaces).isEmpty else {
        throw ScheduleEditError.invalidWeeks(spec)
    }

    var ranges: [ClosedRange<Int>] = []
    for part in spec.split(separator: ",", omittingEmptySubsequences: false) {
        let bounds = part.split(separator: "-", omittingEmptySubsequences: false)
        switch bounds.count {
        case 1:
            guard let n = positiveWeekNumber(String(bounds[0])) else {
                throw ScheduleEditError.invalidWeeks(spec)
            }
            ranges.append(n...n)
        case 2:
            guard let lo = positiveWeekNumber(String(bounds[0])),
                  let hi = positiveWeekNumber(String(bounds[1])),
                  lo <= hi else {
                throw ScheduleEditError.invalidWeeks(spec)
            }
            ranges.append(lo...hi)
        default:
            throw ScheduleEditError.invalidWeeks(spec)
        }
    }
    return ranges
}

private func positiveWeekNumber(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty,
          trimmed.allSatisfy({ $0.isASCII && $0.isNumber }),
          let value = Int(trimmed), value >= 1 else { return nil }
    return value
}

/// 从 `slotId` 这个 class 锚点起，最多能连续覆盖多少个 class 时间点。
/// 遇到 `interruptsSpan != false` 的 break 立即停止；锚点不存在或不是 class 时返回 0。
public func maxSpan(schedule: Schedule, layoutId: String, slotId: String) -> Int {
    guard let layout = schedule.timeLayouts[layoutId],
          let anchorIndex = layout.entries.firstIndex(where: { $0.id == slotId }),
          layout.entries[anchorIndex].type == .`class` else { return 0 }

    var count = 0
    for entry in layout.entries[anchorIndex...] {
        switch entry.type {
        case .`class`:
            count += 1
        case .`break`:
            if entry.interruptsSpan != false { return count }
        }
    }
    return count
}
