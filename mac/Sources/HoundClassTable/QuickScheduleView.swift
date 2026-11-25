import Foundation
import HoundCore
import SwiftUI

/// 快速排课 sheet：选择星期与周次，给当天每个时间块批量指定科目。
///
/// 所有修改先落在本地草稿，只有点击“应用”才通过 `AppModel.applyDaySchedule`
/// 写回课表；取消或关闭 sheet 不会影响模型。
struct QuickScheduleView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var dayKey = "mon"
    @State private var weeksText = ""
    @State private var blocks: [BlockDraft] = []
    @State private var selectedBlockId: String?
    /// 每次写入前的科目快照，用于撤销上一步。
    @State private var history: [[String?]] = []
    @State private var applyError: String?
    @State private var isLoaded = false

    private static let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            controls
            Divider()
            if model.schedule == nil {
                ContentUnavailableView("课表未加载", systemImage: "bolt.slash",
                                       description: Text("加载课表后才能快速排课。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    blockList
                    Divider()
                    subjectPalette
                }
                .frame(maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 760, height: 560)
        .onAppear(perform: loadInitialState)
        .onChange(of: dayKey) { _, _ in
            rebuildBlocks()
            applyError = nil
        }
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("快速排课")
                .font(.title3.bold())
            Text("选择星期与周次，再点科目填入时间块。新规则插在最前面，只覆盖目标周次。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                fieldLabel("星期")
                Picker("星期", selection: $dayKey) {
                    ForEach(Self.dayKeys, id: \.self) { key in
                        Text(weekdayLabel(for: key)).tag(key)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                fieldLabel("周次")
                TextField("如 12 或 9-18", text: $weeksText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                if let layoutName {
                    Text("第 \(model.displayWeek) 周 · \(layoutName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }

            if let weeksProblem {
                Text(weeksProblem)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let mismatchMessage {
                Label(mismatchMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(width: 32, alignment: .trailing)
    }

    // MARK: - 时间块列表

    private var blockList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("时间块")
                    .font(.callout.bold())
                if !blocks.isEmpty {
                    Text("\(blocks.count) 块")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    undo()
                } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }
                .disabled(history.isEmpty)
                .help("撤销上一步科目修改")

                Button {
                    clearAll()
                } label: {
                    Label("清空", systemImage: "eraser")
                }
                .disabled(!blocks.contains { $0.subject != nil })
                .help("清空全部已填科目")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if blocks.isEmpty {
                ContentUnavailableView("这一天没有课", systemImage: "calendar",
                                       description: Text("\(weekdayLabel(for: dayKey))的时间表没有上课时间点。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(blocks) { block in
                            blockRow(block)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func blockRow(_ block: BlockDraft) -> some View {
        let subject = block.subject.flatMap { model.schedule?.subjects[$0] }
        let isSelected = selectedBlockId == block.id

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(block.slotLabel)
                    .font(.callout.bold())
                Text(block.timeLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let subject {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: subject.color))
                        .frame(width: 8, height: 8)
                    Text(subject.name)
                        .font(.callout)
                        .lineLimit(1)
                }
            } else {
                Text("未排")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.15),
                              lineWidth: isSelected ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selectedBlockId = isSelected ? nil : block.id
        }
        .help("点击选中这个时间块，再从右侧科目面板选择科目")
    }

    // MARK: - 科目面板

    private var subjectPalette: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("科目")
                    .font(.callout.bold())
                Spacer()
                Text(selectedBlockId == nil ? "未选中块" : "已选中块")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if subjectOptions.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("还没有科目")
                        .font(.callout.bold())
                    Text("先在工具栏的“科目”里创建科目，再回来快速排课。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 6)],
                              spacing: 6) {
                        ForEach(subjectOptions) { option in
                            subjectButton(option)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .frame(width: 250, alignment: .topLeading)
    }

    private func subjectButton(_ option: SubjectOption) -> some View {
        Button {
            assign(option.id)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: option.color))
                    .frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(option.name)
                        .font(.callout)
                        .lineLimit(1)
                    if let teacher = option.teacher, !teacher.isEmpty {
                        Text(teacher)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(option.teacher.map { "\(option.name) · \($0)" } ?? option.name)
    }

    // MARK: - 底部

    private var footer: some View {
        HStack(spacing: 10) {
            if let applyError {
                Label(applyError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
            Spacer()
            Button("取消") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("应用") { apply() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canApply)
        }
    }

    // MARK: - 状态与动作

    private struct BlockDraft: Identifiable {
        /// 连堂起点的时间点 id，也是 grid 的 key。
        let id: String
        let slots: [String]
        let slotLabel: String
        let timeLabel: String
        var subject: String?
    }

    private struct SubjectOption: Identifiable {
        let id: String
        let name: String
        let color: String
        let teacher: String?
    }

    private var trimmedWeeks: String {
        weeksText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var parsedWeeks: [ClosedRange<Int>]? {
        try? parseWeeksStrict(trimmedWeeks)
    }

    private var weeksProblem: String? {
        guard isLoaded else { return nil }
        do {
            _ = try parseWeeksStrict(trimmedWeeks)
            return nil
        } catch {
            return "周次格式非法，示例：1-8,10,12-16"
        }
    }

    /// 目标周次中，该天生效的时间表与当前显示周不同的周次。
    private var layoutMismatchWeeks: [Int] {
        guard let ranges = parsedWeeks else { return [] }
        let targetLayoutId = model.layoutId(for: dayKey, week: model.displayWeek)
        var result: [Int] = []
        for range in ranges {
            for week in range where model.layoutId(for: dayKey, week: week) != targetLayoutId {
                result.append(week)
            }
        }
        return result
    }

    private var mismatchMessage: String? {
        let weeks = layoutMismatchWeeks
        guard !weeks.isEmpty else { return nil }
        let listed = weeks.prefix(6).map(String.init).joined(separator: "、")
        let suffix = weeks.count > 6 ? " 等 \(weeks.count) 周" : " 周"
        return "目标周次内该天使用的时间表不同，请单周排课（第 \(listed)\(suffix)）"
    }

    private var layoutName: String? {
        guard let schedule = model.schedule else { return nil }
        let id = model.layoutId(for: dayKey, week: model.displayWeek)
        return schedule.timeLayouts[id]?.name ?? id
    }

    private var subjectOptions: [SubjectOption] {
        (model.schedule?.subjects ?? [:])
            .map { SubjectOption(id: $0.key, name: $0.value.name,
                                 color: $0.value.color, teacher: $0.value.teacher) }
            .sorted { lhs, rhs in
                let result = lhs.name.localizedStandardCompare(rhs.name)
                if result == .orderedSame {
                    return lhs.id < rhs.id
                }
                return result == .orderedAscending
            }
    }

    private var canApply: Bool {
        guard model.schedule != nil else { return false }
        guard weeksProblem == nil, layoutMismatchWeeks.isEmpty else { return false }
        return blocks.contains { $0.subject != nil }
    }

    private func loadInitialState() {
        guard !isLoaded else { return }
        isLoaded = true
        weeksText = "\(model.displayWeek)"
        let todayKey = ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
        // 当前显示周包含今天时默认今天，否则从周一排起。
        dayKey = model.displayWeek == model.now?.week ? todayKey : "mon"
        rebuildBlocks()
    }

    /// 按当前显示周与所选星期的 layout 重建时间块：连堂合并为一块，空节各成一块。
    private func rebuildBlocks() {
        selectedBlockId = nil
        history.removeAll()
        blocks = makeBlocks()
    }

    private func makeBlocks() -> [BlockDraft] {
        guard let layout = model.dayLayout(for: dayKey, week: model.displayWeek) else { return [] }
        let week = model.displayWeek
        var consumed = Set<String>()
        var result: [BlockDraft] = []

        for timeEntry in layout.entries where timeEntry.type == .`class` {
            guard !consumed.contains(timeEntry.id) else { continue }
            let resolved = model.entry(dayKey: dayKey, slotId: timeEntry.id, week: week)
            let slots = resolved
                .map { model.blockSlots(for: $0, dayKey: dayKey, week: week) }
                ?? [timeEntry.id]
            let blockSlots = slots.isEmpty ? [timeEntry.id] : slots
            consumed.formUnion(blockSlots)

            let first = layout.entries.first { $0.id == blockSlots.first } ?? timeEntry
            let last = layout.entries.first { $0.id == blockSlots.last } ?? timeEntry
            result.append(BlockDraft(
                id: resolved?.blockStart ?? timeEntry.id,
                slots: blockSlots,
                slotLabel: slotLabel(slots: blockSlots, layout: layout),
                timeLabel: "\(first.start)–\(last.end)",
                subject: resolved?.subject
            ))
        }
        return result
    }

    private func slotLabel(slots: [String], layout: Schedule.TimeLayout) -> String {
        let names = slots.compactMap { id in
            layout.entries.first { $0.id == id }?.name
        }
        guard let first = names.first else { return slots.first ?? "" }
        guard names.count > 1, let last = names.last else { return first }
        if let firstNumber = numberToken(in: first), let lastNumber = numberToken(in: last) {
            return "第\(firstNumber)-\(lastNumber)节"
        }
        return "\(first)–\(last)"
    }

    private func numberToken(in name: String) -> String? {
        let digits = name.filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }

    private func assign(_ subjectId: String) {
        let targetIndex: Int?
        if let selectedBlockId {
            targetIndex = blocks.firstIndex { $0.id == selectedBlockId }
        } else {
            targetIndex = blocks.firstIndex { $0.subject == nil }
        }
        guard let index = targetIndex else { return }

        pushHistory()
        blocks[index].subject = subjectId
        // 没有选中块时依次填空：写入后自动前进到下一个空块。
        if selectedBlockId == nil {
            selectedBlockId = blocks.indices
                .first { $0 > index && blocks[$0].subject == nil }
                .map { blocks[$0].id }
        }
        applyError = nil
    }

    private func pushHistory() {
        history.append(blocks.map(\.subject))
    }

    private func undo() {
        guard let snapshot = history.popLast(), snapshot.count == blocks.count else { return }
        for index in blocks.indices {
            blocks[index].subject = snapshot[index]
        }
        applyError = nil
    }

    private func clearAll() {
        guard blocks.contains(where: { $0.subject != nil }) else { return }
        pushHistory()
        for index in blocks.indices {
            blocks[index].subject = nil
        }
        selectedBlockId = nil
        applyError = nil
    }

    private func apply() {
        guard canApply else { return }
        let assignments = blocks.compactMap { block -> HoundCore.DayScheduleAssignment? in
            guard let subject = block.subject else { return nil }
            return HoundCore.DayScheduleAssignment(
                slotId: block.id,
                subject: subject,
                span: block.slots.count > 1 ? block.slots.count : nil
            )
        }
        do {
            try model.applyDaySchedule(dayKey: dayKey, weeks: trimmedWeeks,
                                       assignments: assignments)
            dismiss()
        } catch {
            applyError = error.localizedDescription
        }
    }
}
