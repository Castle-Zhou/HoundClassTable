import Foundation

/// 快速排课的单块分配：从 `slotId` 起的连续 `span` 个 class 时间点设为 `subject`。
public struct DayScheduleAssignment: Equatable {
    public var slotId: String
    public var subject: String
    /// 连堂节数；省略或 <= 1 表示单节。
    public var span: Int?

    public init(slotId: String, subject: String, span: Int? = nil) {
        self.slotId = slotId
        self.subject = subject
        self.span = span
    }
}

/// 科目编辑请求：originalId 为 nil 表示新建；否则表示把原 id 改名为 newId。
public struct SubjectChange: Equatable {
    public var originalId: String?
    public var newId: String
    public var subject: Schedule.Subject

    public init(originalId: String?, newId: String, subject: Schedule.Subject) {
        self.originalId = originalId
        self.newId = newId
        self.subject = subject
    }
}

/// 可测试的课表编辑辅助：每次修改都先写入副本，校验通过后才落地。
/// 失败时 `schedule` 保持原值，调用方可以直接展示错误并继续使用旧课表。
public struct ScheduleEditor {
    public private(set) var schedule: Schedule

    public init(schedule: Schedule) {
        self.schedule = schedule
    }

    /// 批量应用科目新增/改名/字段修改，并把 grid 中引用的旧 id 迁移到新 id。
    /// 支持 id 互换；所有修改一次性校验，失败不落地。
    public mutating func applySubjectChanges(_ changes: [SubjectChange]) throws {
        var updated = schedule
        var normalized: [(originalId: String?, newId: String, subject: Schedule.Subject)] = []
        var seenNewIds = Set<String>()

        for change in changes {
            let newId = change.newId.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !newId.isEmpty else {
                throw ScheduleEditError.invalidSubjectId(change.newId)
            }
            if let originalId = change.originalId,
               updated.subjects[originalId] == nil {
                throw ScheduleEditError.unknownSubject(originalId)
            }
            guard seenNewIds.insert(newId).inserted else {
                throw ScheduleEditError.duplicateSubjectId(newId)
            }
            normalized.append((change.originalId, newId, change.subject))
        }

        // 先从可用 id 池里移除所有被改名的旧 id，再检查新 id 是否冲突。
        var finalIds = Set(updated.subjects.keys)
        for change in normalized {
            if let originalId = change.originalId {
                finalIds.remove(originalId)
            }
        }
        for change in normalized {
            guard finalIds.insert(change.newId).inserted else {
                throw ScheduleEditError.duplicateSubjectId(change.newId)
            }
        }

        var mapping: [String: String] = [:]
        for change in normalized {
            if let originalId = change.originalId, originalId != change.newId {
                mapping[originalId] = change.newId
            }
        }

        for change in normalized {
            if let originalId = change.originalId {
                updated.subjects.removeValue(forKey: originalId)
            }
        }
        for change in normalized {
            updated.subjects[change.newId] = change.subject
        }

        if !mapping.isEmpty {
            for dayKey in updated.grid.keys {
                guard var cells = updated.grid[dayKey] else { continue }
                for slotId in cells.keys {
                    guard var rules = cells[slotId] else { continue }
                    for index in rules.indices {
                        if let mapped = mapping[rules[index].subject] {
                            rules[index].subject = mapped
                        }
                    }
                    cells[slotId] = rules
                }
                updated.grid[dayKey] = cells
            }
        }

        try validateSchedule(updated)
        schedule = updated
    }

    /// 覆盖某天某时间点的完整规则数组；空数组表示删除该格子。
    public mutating func setRules(dayKey: String, slotId: String,
                                  rules: [Schedule.Rule]) throws {
        var updated = schedule
        if rules.isEmpty {
            if var cells = updated.grid[dayKey] {
                cells.removeValue(forKey: slotId)
                if cells.isEmpty {
                    updated.grid.removeValue(forKey: dayKey)
                } else {
                    updated.grid[dayKey] = cells
                }
            }
        } else {
            updated.grid[dayKey, default: [:]][slotId] = rules
        }
        try validateSchedule(updated)
        schedule = updated
    }

    /// 快速排课：用 `assignments` 替换目标周次中某天的完整安排。
    ///
    /// 先从该天现有规则中扣除目标周次（跨周规则会按周拆开，其余周次保留），
    /// 再按锚点写入新的 `{weeks, subject, span}` 规则；没有出现在 `assignments`
    /// 中的时间点在目标周次内即为空堂。空分配为无操作，避免误清空。
    /// 所有修改先在副本上完成，再统一 `validateSchedule`，校验失败时
    /// `schedule` 保持不变。
    public mutating func applyDaySchedule(dayKey: String, weeks: String,
                                          assignments: [DayScheduleAssignment]) throws {
        let spec = weeks.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetWeeks = try parseWeeksStrict(spec)
        guard !assignments.isEmpty else { return }

        var updated = schedule
        if var cells = updated.grid[dayKey] {
            for slotId in Array(cells.keys) {
                guard var rules = cells[slotId] else { continue }
                rules = rules.compactMap { rule in
                    var rule = rule
                    let remaining = subtractingWeeks(targetWeeks, from: parseWeeks(rule.weeks))
                    guard !remaining.isEmpty else { return nil }
                    rule.weeks = weeksString(remaining)
                    return rule
                }
                if rules.isEmpty {
                    cells.removeValue(forKey: slotId)
                } else {
                    cells[slotId] = rules
                }
            }
            if cells.isEmpty {
                updated.grid.removeValue(forKey: dayKey)
            } else {
                updated.grid[dayKey] = cells
            }
        }

        var cells = updated.grid[dayKey] ?? [:]
        for assignment in assignments {
            let span = assignment.span.flatMap { $0 > 1 ? $0 : nil }
            let rule = Schedule.Rule(weeks: spec, subject: assignment.subject, span: span)
            var rules = cells[assignment.slotId] ?? []
            rules.insert(rule, at: 0)
            cells[assignment.slotId] = rules
        }
        updated.grid[dayKey] = cells

        try validateSchedule(updated)
        schedule = updated
    }

    /// 替换整套时间表与默认时间表 id；校验失败时不落地。
    ///
    /// 会触发 `validateSchedule`，因此 `defaultLayoutId` 必须存在于 `layouts`，
    /// 且现有 grid 中所有 `span > 1` 的规则都必须在新时间表中依然成立。
    public mutating func replaceTimeLayouts(_ layouts: [String: Schedule.TimeLayout],
                                            defaultLayoutId: String) throws {
        var updated = schedule
        updated.timeLayouts = layouts
        updated.meta.defaultTimeLayout = defaultLayoutId
        try validateSchedule(updated)
        schedule = updated
    }

    /// 新增或覆盖科目。
    public mutating func upsertSubject(id: String, subject: Schedule.Subject) throws {
        var updated = schedule
        updated.subjects[id] = subject
        try validateSchedule(updated)
        schedule = updated
    }

    /// 删除未被任何格子引用的科目；仍有引用时抛 `ScheduleEditError.subjectInUse`。
    public mutating func deleteSubject(id: String) throws {
        let count = referenceCount(forSubject: id)
        guard count == 0 else {
            throw ScheduleEditError.subjectInUse(id: id, count: count)
        }
        var updated = schedule
        updated.subjects.removeValue(forKey: id)
        try validateSchedule(updated)
        schedule = updated
    }

    /// 统计所有星期、所有格子中以该时间点 id 为 key 的规则条数。
    public func referenceCount(forEntryId id: String) -> Int {
        schedule.grid.values.reduce(0) { dayTotal, cells in
            dayTotal + (cells[id]?.count ?? 0)
        }
    }

    /// 统计所有星期、所有格子中引用该科目的规则条数。
    public func referenceCount(forSubject id: String) -> Int {
        schedule.grid.values.reduce(0) { dayTotal, cells in
            dayTotal + cells.values.reduce(0) { cellTotal, rules in
                cellTotal + rules.filter { $0.subject == id }.count
            }
        }
    }
}

/// 从周次区间集合中扣除 `removal`，用于只替换目标周次并保留其余周次。
private func subtractingWeeks(_ removal: [ClosedRange<Int>],
                              from ranges: [ClosedRange<Int>]) -> [ClosedRange<Int>] {
    var result = ranges
    for removed in removal {
        var remaining: [ClosedRange<Int>] = []
        for range in result {
            if removed.upperBound < range.lowerBound || removed.lowerBound > range.upperBound {
                remaining.append(range)
                continue
            }
            if removed.lowerBound > range.lowerBound {
                remaining.append(range.lowerBound...(removed.lowerBound - 1))
            }
            if removed.upperBound < range.upperBound {
                remaining.append((removed.upperBound + 1)...range.upperBound)
            }
        }
        result = remaining
    }
    return result
}

/// 把周次区间集合写回 `weeks` 字符串（升序、单周不写区间）。
private func weeksString(_ ranges: [ClosedRange<Int>]) -> String {
    ranges.map { range in
        range.lowerBound == range.upperBound
            ? "\(range.lowerBound)"
            : "\(range.lowerBound)-\(range.upperBound)"
    }.joined(separator: ",")
}

/// 以自午夜起的分钟数表示的时间点起止，供纯函数形式的时间重排使用。
public struct TimePointRange: Equatable {
    public var id: String
    public var startMinutes: Int
    public var endMinutes: Int

    public init(id: String, startMinutes: Int, endMinutes: Int) {
        self.id = id
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }
}

/// 修改某个时间点的开始时间（DatePicker 输入路径）：
/// 新开始不早于 0，保持原时长并按开始时间稳定重排；
/// 若结束越过新顺序中后一个时间点的开始，则把结束收到后者开始，
/// 并保证至少比开始晚 1 分钟。未找到 `id` 时原样返回。
public func retimedTimePoints(_ points: [TimePointRange], changeStartOf id: String,
                              to newStartMinutes: Int) -> [TimePointRange] {
    guard let index = points.firstIndex(where: { $0.id == id }) else { return points }

    var updated = points
    let duration = max(1, points[index].endMinutes - points[index].startMinutes)
    var start = max(0, newStartMinutes)
    // 结束不能超过 23:59；若已无空间，回退一分钟保证 1 分钟的正时长。
    var end = min(start + duration, 1439)
    if end <= start {
        start = min(start, 1438)
        end = start + 1
    }
    updated[index].startMinutes = start
    updated[index].endMinutes = end

    // 稳定排序：开始时间相同的条目保持原有先后。
    updated = updated.enumerated()
        .sorted { lhs, rhs in
            if lhs.element.startMinutes != rhs.element.startMinutes {
                return lhs.element.startMinutes < rhs.element.startMinutes
            }
            return lhs.offset < rhs.offset
        }
        .map(\.element)

    guard let newIndex = updated.firstIndex(where: { $0.id == id }),
          newIndex + 1 < updated.count else { return updated }
    let nextStart = updated[newIndex + 1].startMinutes
    if updated[newIndex].endMinutes > nextStart {
        updated[newIndex].endMinutes = max(updated[newIndex].startMinutes + 1, nextStart)
    }
    return updated
}
