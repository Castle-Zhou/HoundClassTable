import Foundation

/// 可测试的课表编辑辅助：每次修改都先写入副本，校验通过后才落地。
/// 失败时 `schedule` 保持原值，调用方可以直接展示错误并继续使用旧课表。
public struct ScheduleEditor {
    public private(set) var schedule: Schedule

    public init(schedule: Schedule) {
        self.schedule = schedule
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
