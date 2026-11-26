import Foundation
import HoundCore
import SwiftUI

/// 快速排课 sheet：选择星期与周次，按节次逐节安排当天的课程。
///
/// 每一节单独成行；连堂的后续节显示为“连堂”。进入时选中第一节，
/// 点击科目写入当前选中节并自动前进。所有修改先落在本地草稿，
/// 只有点击“应用”才通过 `AppModel.applyDaySchedule` 替换目标周次当天的安排；
/// 取消或关闭 sheet 不会影响模型。
struct QuickScheduleView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var dayKey = "mon"
    @State private var weeksText = ""
    @State private var slots: [SlotDraft] = []
    @State private var selectedSlotId: String?
    /// 每次写入前的草稿快照，用于撤销上一步。
    @State private var history: [[SlotDraft]] = []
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
                    slotList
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
            rebuildSlots()
            applyError = nil
        }
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("快速排课")
                .font(.title3.bold())
            Text("选择星期与周次，再点科目填入当前选中的节。应用后会替换目标周次当天的安排。")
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

    // MARK: - 节次列表

    private var slotList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("节次")
                    .font(.callout.bold())
                if !slots.isEmpty {
                    Text("\(slots.count) 节")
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
                .disabled(!slots.contains { $0.subject != nil || $0.isContinuation })
                .help("清空全部已填科目")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if slots.isEmpty {
                ContentUnavailableView("这一天没有课", systemImage: "calendar",
                                       description: Text("\(weekdayLabel(for: dayKey))的时间表没有上课时间点。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(slots) { slot in
                                slotRow(slot)
                                    .id(slot.id)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onChange(of: selectedSlotId) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.15)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func slotRow(_ slot: SlotDraft) -> some View {
        let subject = displaySubject(for: slot)
        let isSelected = selectedSlotId == slot.id

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.label)
                    .font(.callout.bold())
                Text(slot.timeLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if let subject {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(hex: subject.color))
                        .frame(width: 8, height: 8)
                    Text(slot.isContinuation ? "连堂" : subject.name)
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
            selectedSlotId = slot.id
        }
        .help("点击选中这一节，再从右侧科目面板选择科目")
    }

    // MARK: - 科目面板

    private var subjectPalette: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("科目")
                    .font(.callout.bold())
                Spacer()
                Text(selectedSlotLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Button {
                    makeContinuation()
                } label: {
                    Label("连堂", systemImage: "link")
                }
                .disabled(!canMakeContinuation)
                .help("把当前节设为上一节课程的连堂，并前进到下一节")

                Button {
                    skip()
                } label: {
                    Label("跳过", systemImage: "arrow.right")
                }
                .disabled(!canSkip)
                .help("不改动当前节，前进到下一节")
                Spacer(minLength: 0)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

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

    private struct SlotDraft: Identifiable, Equatable {
        /// class 时间点 id，也是 grid 的 key 和列表行 id。
        let id: String
        let label: String
        let timeLabel: String
        var subject: String?
        /// 是否为上一节课程（或更早锚点）的连堂延续。
        var isContinuation: Bool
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

    private var selectedIndex: Int? {
        guard let selectedSlotId else { return nil }
        return slots.firstIndex { $0.id == selectedSlotId }
    }

    private var selectedSlotLabel: String {
        guard let index = selectedIndex else { return "未选中节" }
        return slots[index].label
    }

    /// 当前节的上一节（或连堂锚点）没有课程时，不能设为连堂。
    private var canMakeContinuation: Bool {
        guard let index = selectedIndex,
              index > 0,
              !slots[index].isContinuation,
              let anchor = anchorIndex(before: index),
              slots[anchor].subject != nil,
              let schedule = model.schedule else { return false }
        let layoutId = model.layoutId(for: dayKey, week: model.displayWeek)
        let limit = maxSpan(schedule: schedule, layoutId: layoutId, slotId: slots[anchor].id)
        return index - anchor + 1 <= limit
    }

    private var canSkip: Bool {
        guard let index = selectedIndex else { return false }
        return index + 1 < slots.count
    }

    private var canApply: Bool {
        guard model.schedule != nil else { return false }
        guard weeksProblem == nil, layoutMismatchWeeks.isEmpty else { return false }
        return slots.contains { !$0.isContinuation && $0.subject != nil }
    }

    private func loadInitialState() {
        guard !isLoaded else { return }
        isLoaded = true
        weeksText = "\(model.displayWeek)"
        let todayKey = ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
        // 当前显示周包含今天时默认今天，否则从周一排起。
        dayKey = model.displayWeek == model.now?.week ? todayKey : "mon"
        rebuildSlots()
    }

    /// 按当前显示周与所选星期的 layout 重建节次：每节一行，连堂的后续节标记为延续。
    private func rebuildSlots() {
        history.removeAll()
        slots = makeSlots()
        selectedSlotId = slots.first?.id
    }

    private func makeSlots() -> [SlotDraft] {
        guard let layout = model.dayLayout(for: dayKey, week: model.displayWeek) else { return [] }
        let week = model.displayWeek
        return layout.entries.compactMap { entry in
            guard entry.type == .`class` else { return nil }
            let resolved = model.entry(dayKey: dayKey, slotId: entry.id, week: week)
            return SlotDraft(
                id: entry.id,
                label: entry.name,
                timeLabel: "\(entry.start)–\(entry.end)",
                subject: resolved?.subject,
                isContinuation: resolved.map { $0.blockStart != entry.id } ?? false
            )
        }
    }

    /// 连堂延续行显示锚点的科目；普通行显示自己的科目。
    private func displaySubject(for slot: SlotDraft) -> Schedule.Subject? {
        let subjectId: String?
        if slot.isContinuation {
            subjectId = anchorIndex(for: slot.id).flatMap { slots[$0].subject }
        } else {
            subjectId = slot.subject
        }
        return subjectId.flatMap { model.schedule?.subjects[$0] }
    }

    /// 某一节所属连堂块的锚点（非延续行返回自身）。
    private func anchorIndex(for id: String) -> Int? {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return nil }
        guard slots[index].isContinuation else { return index }
        return anchorIndex(before: index)
    }

    /// 严格位于 `index` 之前的最近锚点行。
    private func anchorIndex(before index: Int) -> Int? {
        var cursor = index - 1
        while cursor >= 0 {
            if !slots[cursor].isContinuation { return cursor }
            cursor -= 1
        }
        return nil
    }

    private func assign(_ subjectId: String) {
        guard let index = selectedIndex else { return }
        pushHistory()
        slots[index].isContinuation = false
        slots[index].subject = subjectId
        applyError = nil
        advanceSelection(from: index)
    }

    /// 把当前节标记为上一节课程的连堂延续。
    private func makeContinuation() {
        guard canMakeContinuation,
              let index = selectedIndex,
              let anchor = anchorIndex(before: index),
              let subject = slots[anchor].subject else { return }
        pushHistory()
        slots[index].isContinuation = true
        slots[index].subject = subject
        applyError = nil
        advanceSelection(from: index)
    }

    private func skip() {
        guard let index = selectedIndex else { return }
        advanceSelection(from: index)
    }

    private func advanceSelection(from index: Int) {
        guard index + 1 < slots.count else { return }
        selectedSlotId = slots[index + 1].id
    }

    private func pushHistory() {
        history.append(slots)
    }

    private func undo() {
        guard let snapshot = history.popLast() else { return }
        slots = snapshot
        if let selectedSlotId,
           !slots.contains(where: { $0.id == selectedSlotId }) {
            self.selectedSlotId = slots.first?.id
        }
        applyError = nil
    }

    private func clearAll() {
        guard slots.contains(where: { $0.subject != nil || $0.isContinuation }) else { return }
        pushHistory()
        for index in slots.indices {
            slots[index].subject = nil
            slots[index].isContinuation = false
        }
        selectedSlotId = slots.first?.id
        applyError = nil
    }

    /// 每个锚点生成一条分配，span = 锚点后连续的连堂行数 + 1。
    private func makeAssignments() -> [HoundCore.DayScheduleAssignment] {
        var assignments: [HoundCore.DayScheduleAssignment] = []
        var index = 0
        while index < slots.count {
            guard !slots[index].isContinuation, let subject = slots[index].subject else {
                index += 1
                continue
            }
            var span = 1
            while index + span < slots.count, slots[index + span].isContinuation {
                span += 1
            }
            assignments.append(HoundCore.DayScheduleAssignment(
                slotId: slots[index].id,
                subject: subject,
                span: span > 1 ? span : nil
            ))
            index += span
        }
        return assignments
    }

    private func apply() {
        guard canApply else { return }
        do {
            try model.applyDaySchedule(dayKey: dayKey, weeks: trimmedWeeks,
                                       assignments: makeAssignments())
            dismiss()
        } catch {
            applyError = error.localizedDescription
        }
    }
}
