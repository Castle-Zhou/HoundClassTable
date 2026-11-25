import Foundation

/// 将课表序列化为确定性的 JSONC 文本。
///
/// 顶层字段顺序固定为 formatVersion、meta、timeLayouts、dayLayouts、subjects、grid；
/// timeLayouts 与 subjects 的 key 排序输出，dayLayouts 按 mon...sun 排列且规则保持
/// 数组顺序，grid 按 mon...sun 排列、星期内按默认时间表中 class 时间点的顺序排列，
/// 只输出有非空规则的格子与有规则的 dayLayouts 日期。
/// 可省略的默认值（span == 1、weekParity/teacher/location 为 nil、shortName 为 nil 或空）
/// 不会写出；break 的 interruptsSpan 始终显式写出，因此 parse → serialize → parse 稳定。
public func serializeSchedule(_ schedule: Schedule) -> String {
    var sections = [
        metaSection(schedule),
        timeLayoutsSection(schedule),
    ]
    let dayLayoutsLines = dayLayoutsSection(schedule)
    if !dayLayoutsLines.isEmpty {
        sections.append(dayLayoutsLines)
    }
    sections.append(subjectsSection(schedule))
    sections.append(gridSection(schedule))

    var lines = [
        "// HoundClassTable 课表",
        "// 由 HoundClassTable 保存；手写修改后可直接重新加载。",
        "{",
    ]
    for (index, section) in sections.enumerated() {
        var sectionLines = section
        if index < sections.count - 1 {
            sectionLines[sectionLines.count - 1] += ","
            sectionLines.append("")
        }
        lines.append(contentsOf: sectionLines)
    }
    lines.append("}")
    return lines.joined(separator: "\n") + "\n"
}

// MARK: - 顶层分节

private func metaSection(_ schedule: Schedule) -> [String] {
    [
        "  \"formatVersion\": \(schedule.formatVersion),",
        "",
        "  // 课表元信息",
        "  \"meta\": {",
        "    \"name\": \(jsonQuoted(schedule.meta.name)),",
        "    \"semesterStart\": \(jsonQuoted(schedule.meta.semesterStart)),",
        "    \"defaultTimeLayout\": \(jsonQuoted(schedule.meta.defaultTimeLayout))",
        "  }",
    ]
}

private func timeLayoutsSection(_ schedule: Schedule) -> [String] {
    var lines = ["  // 作息时间表", "  \"timeLayouts\": {"]
    let keys = schedule.timeLayouts.keys.sorted()

    if keys.isEmpty {
        lines[lines.count - 1] += "}"
        return lines
    }

    for (index, key) in keys.enumerated() {
        guard let layout = schedule.timeLayouts[key] else { continue }
        var block = layoutBlock(key: key, layout: layout)
        if index < keys.count - 1 {
            block[block.count - 1] += ","
        }
        lines.append(contentsOf: block)
    }
    lines.append("  }")
    return lines
}

private func dayLayoutsSection(_ schedule: Schedule) -> [String] {
    let dayOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    let knownDays = Set(dayOrder)
    var orderedDays = dayOrder.filter { !(schedule.dayLayouts[$0] ?? []).isEmpty }
    orderedDays += schedule.dayLayouts.keys
        .filter { !knownDays.contains($0) && !(schedule.dayLayouts[$0] ?? []).isEmpty }
        .sorted()

    guard !orderedDays.isEmpty else { return [] }

    var lines = ["  // 按星期选择时间表", "  \"dayLayouts\": {"]
    for (dayIndex, day) in orderedDays.enumerated() {
        guard let rules = schedule.dayLayouts[day], !rules.isEmpty else { continue }

        var dayLines = ["    \(jsonQuoted(day)): ["]
        for (index, rule) in rules.enumerated() {
            var line = "      \(dayLayoutRuleObject(rule))"
            if index < rules.count - 1 {
                line += ","
            }
            dayLines.append(line)
        }
        dayLines.append("    ]")
        if dayIndex < orderedDays.count - 1 {
            dayLines[dayLines.count - 1] += ","
        }
        lines.append(contentsOf: dayLines)
    }
    lines.append("  }")
    return lines
}

private func subjectsSection(_ schedule: Schedule) -> [String] {
    var lines = ["  // 科目", "  \"subjects\": {"]
    let keys = schedule.subjects.keys.sorted()

    if keys.isEmpty {
        lines[lines.count - 1] += "}"
        return lines
    }

    for (index, key) in keys.enumerated() {
        guard let subject = schedule.subjects[key] else { continue }
        var line = "    \(jsonQuoted(key)): \(subjectObject(subject))"
        if index < keys.count - 1 {
            line += ","
        }
        lines.append(line)
    }
    lines.append("  }")
    return lines
}

private func gridSection(_ schedule: Schedule) -> [String] {
    let dayOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    let knownDays = Set(dayOrder)
    var orderedDays = dayOrder.filter { schedule.grid[$0] != nil }
    orderedDays += schedule.grid.keys.filter { !knownDays.contains($0) }.sorted()

    var dayBlocks: [[String]] = []
    for day in orderedDays {
        guard let cells = schedule.grid[day] else { continue }
        let blocks = cellBlocks(cells: cells, schedule: schedule)
        guard !blocks.isEmpty else { continue }

        var lines = ["    // \(dayName(day))", "    \(jsonQuoted(day)): {"]
        for (index, block) in blocks.enumerated() {
            var blockLines = block
            if index < blocks.count - 1 {
                blockLines[blockLines.count - 1] += ","
            }
            lines.append(contentsOf: blockLines)
        }
        lines.append("    }")
        dayBlocks.append(lines)
    }

    var lines = ["  // 课表网格", "  \"grid\": {"]
    if dayBlocks.isEmpty {
        lines[lines.count - 1] += "}"
        return lines
    }

    for (index, block) in dayBlocks.enumerated() {
        var blockLines = block
        if index < dayBlocks.count - 1 {
            blockLines[blockLines.count - 1] += ","
        }
        lines.append(contentsOf: blockLines)
    }
    lines.append("  }")
    return lines
}

// MARK: - 嵌套结构

private func layoutBlock(key: String, layout: Schedule.TimeLayout) -> [String] {
    var lines = [
        "    \(jsonQuoted(key)): {",
        "      \"name\": \(jsonQuoted(layout.name)),",
    ]

    if layout.entries.isEmpty {
        lines.append("      \"entries\": []")
    } else {
        lines.append("      \"entries\": [")
        for (index, entry) in layout.entries.enumerated() {
            var line = "        \(timeEntryObject(entry))"
            if index < layout.entries.count - 1 {
                line += ","
            }
            lines.append(line)
        }
        lines.append("      ]")
    }

    lines.append("    }")
    return lines
}

/// 星期内的格子顺序：先按默认时间表中 class 时间点的顺序，
/// 再补上默认时间表里没有对应 class 的 key（按字典序）。
private func cellBlocks(cells: [String: [Schedule.Rule]],
                        schedule: Schedule) -> [[String]] {
    var orderedIds: [String] = []
    var classIds = Set<String>()

    if let layout = schedule.timeLayouts[schedule.meta.defaultTimeLayout] {
        for entry in layout.entries where entry.type == .`class` {
            classIds.insert(entry.id)
            guard let rules = cells[entry.id], !rules.isEmpty else { continue }
            orderedIds.append(entry.id)
        }
    }
    orderedIds += cells.keys
        .filter { !classIds.contains($0) && !(cells[$0] ?? []).isEmpty }
        .sorted()

    return orderedIds.map { cellBlock(slotId: $0, rules: cells[$0] ?? []) }
}

private func cellBlock(slotId: String, rules: [Schedule.Rule]) -> [String] {
    guard !rules.isEmpty else {
        return ["      \(jsonQuoted(slotId)): []"]
    }
    if rules.count == 1 {
        return ["      \(jsonQuoted(slotId)): [ \(ruleObject(rules[0])) ]"]
    }

    var lines = ["      \(jsonQuoted(slotId)): ["]
    for (index, rule) in rules.enumerated() {
        var line = "        \(ruleObject(rule))"
        if index < rules.count - 1 {
            line += ","
        }
        lines.append(line)
    }
    lines.append("      ]")
    return lines
}

private func timeEntryObject(_ entry: Schedule.TimeEntry) -> String {
    var fields = [
        "\"id\": \(jsonQuoted(entry.id))",
        "\"name\": \(jsonQuoted(entry.name))",
        "\"type\": \(jsonQuoted(entry.type.rawValue))",
        "\"start\": \(jsonQuoted(entry.start))",
        "\"end\": \(jsonQuoted(entry.end))",
    ]
    if entry.type == .`break` {
        // 课间是否打断连堂是显式配置：break 总是写出该字段。
        fields.append("\"interruptsSpan\": \(entry.interruptsSpan ?? true)")
    }
    return "{ " + fields.joined(separator: ", ") + " }"
}

private func subjectObject(_ subject: Schedule.Subject) -> String {
    var fields = [
        "\"name\": \(jsonQuoted(subject.name))",
    ]
    if let shortName = subject.shortName, !shortName.isEmpty {
        fields.append("\"shortName\": \(jsonQuoted(shortName))")
    }
    fields.append("\"color\": \(jsonQuoted(subject.color))")
    if let teacher = subject.teacher {
        fields.append("\"teacher\": \(jsonQuoted(teacher))")
    }
    if let location = subject.location {
        fields.append("\"location\": \(jsonQuoted(location))")
    }
    return "{ " + fields.joined(separator: ", ") + " }"
}

private func ruleObject(_ rule: Schedule.Rule) -> String {
    var fields = ["\"weeks\": \(jsonQuoted(rule.weeks))"]
    if let parity = rule.weekParity {
        fields.append("\"weekParity\": \(jsonQuoted(parity))")
    }
    fields.append("\"subject\": \(jsonQuoted(rule.subject))")
    if let location = rule.location {
        fields.append("\"location\": \(jsonQuoted(location))")
    }
    if let span = rule.span, span != 1 {
        fields.append("\"span\": \(span)")
    }
    return "{ " + fields.joined(separator: ", ") + " }"
}

private func dayLayoutRuleObject(_ rule: Schedule.DayLayoutRule) -> String {
    var fields = ["\"weeks\": \(jsonQuoted(rule.weeks))"]
    if let parity = rule.weekParity {
        fields.append("\"weekParity\": \(jsonQuoted(parity))")
    }
    fields.append("\"layout\": \(jsonQuoted(rule.layout))")
    return "{ " + fields.joined(separator: ", ") + " }"
}

private func dayName(_ day: String) -> String {
    switch day {
    case "mon": return "周一"
    case "tue": return "周二"
    case "wed": return "周三"
    case "thu": return "周四"
    case "fri": return "周五"
    case "sat": return "周六"
    case "sun": return "周日"
    default: return day
    }
}

/// 完整 JSON 字符串转义：引号、反斜杠与所有控制字符都转义，其余 Unicode 原样保留。
private func jsonQuoted(_ value: String) -> String {
    var out = "\""
    out.reserveCapacity(value.utf8.count + 2)
    for scalar in value.unicodeScalars {
        switch scalar {
        case "\"": out += "\\\""
        case "\\": out += "\\\\"
        case "\n": out += "\\n"
        case "\r": out += "\\r"
        case "\t": out += "\\t"
        case "\u{08}": out += "\\b"
        case "\u{0C}": out += "\\f"
        default:
            if scalar.value < 0x20 {
                out += String(format: "\\u%04x", scalar.value)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
    }
    out += "\""
    return out
}
