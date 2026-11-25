import Foundation
import HoundCore
import SwiftUI

/// 正在编辑的格子：`sheet(item:)` 的标识。
struct CellEditContext: Identifiable, Equatable {
    let dayKey: String
    let slotId: String

    var id: String { "\(dayKey)/\(slotId)" }
}

/// 编辑某天某节的周次规则：本地草稿验证通过后才写回模型，规则为空表示清空这一节。
struct CellEditorView: View {
    @ObservedObject var model: AppModel
    let dayKey: String
    let slotId: String
    /// 父级把编辑目标切到连堂起点；不提供时只在 sheet 内切换。
    var onSwitchToBlockStart: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss

    /// 当前编辑目标：连堂覆盖时可以从被覆盖的物理节切到块起点。
    @State private var activeSlotId: String
    @State private var drafts: [RuleDraft] = []
    @State private var applyError: String?

    init(model: AppModel, dayKey: String, slotId: String,
         onSwitchToBlockStart: ((String) -> Void)? = nil) {
        self.model = model
        self.dayKey = dayKey
        self.slotId = slotId
        self.onSwitchToBlockStart = onSwitchToBlockStart
        _activeSlotId = State(initialValue: slotId)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let covering = coveringEntry {
                coverageNotice(covering)
            }
            Divider()
            ruleListHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if model.schedule?.subjects.isEmpty ?? true {
                        noSubjectsHint
                    } else if drafts.isEmpty {
                        emptyDraftHint
                    } else {
                        ForEach($drafts) { $draft in
                            ruleCard(draft: $draft)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 560, height: 540)
        .onAppear(perform: reloadDrafts)
        .onChange(of: slotId) { _, newValue in
            activeSlotId = newValue
            reloadDrafts()
        }
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("编辑 \(weekdayLabel(for: dayKey)) \(slotName(for: activeSlotId))")
                .font(.title3.bold())
            HStack(spacing: 6) {
                if let timeEntry = timeEntry(for: activeSlotId) {
                    Text("\(timeEntry.start)–\(timeEntry.end)")
                        .font(.caption.monospacedDigit())
                }
                if let schedule = model.schedule {
                    let layoutId = model.layoutId(for: dayKey, week: model.displayWeek)
                    Text(schedule.timeLayouts[layoutId]?.name ?? layoutId)
                        .font(.caption)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary.opacity(0.6), in: Capsule())
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    /// 当前物理节被更早的连堂规则覆盖时提示实际生效的是块起点。
    private var coveringEntry: ClassEntry? {
        guard let entry = model.entry(dayKey: dayKey, slotId: activeSlotId,
                                      week: model.displayWeek),
              entry.span > 1, entry.blockStart != activeSlotId
        else { return nil }
        return entry
    }

    private func coverageNotice(_ entry: ClassEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "link")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("本节由 \(slotName(for: entry.blockStart)) 起的连堂（\(entry.span) 节）覆盖，"
                    + "在第 \(model.displayWeek) 周修改本节的规则不会显示在课表上。")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button("编辑连堂起点") {
                    switchTarget(to: entry.blockStart)
                }
                .buttonStyle(.bordered)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var ruleListHeader: some View {
        HStack {
            Text("周次规则")
                .font(.callout.bold())
            if !drafts.isEmpty {
                Text("\(drafts.count) 条")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                addDraft()
            } label: {
                Label("添加规则", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .disabled(model.schedule?.subjects.isEmpty ?? true)
        }
    }

    // MARK: - 规则卡片

    private func ruleCard(draft: Binding<RuleDraft>) -> some View {
        let value = draft.wrappedValue
        let weeksProblem = weeksError(value.weeks)
        let defaultLocation = model.schedule?.subjects[value.subject]?.location ?? ""

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("规则")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    drafts.removeAll { $0.id == value.id }
                } label: {
                    Label("删除规则", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("删除这条规则")
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    fieldLabel("科目")
                        .gridColumnAlignment(.trailing)
                    Picker("科目", selection: draft.subject) {
                        ForEach(subjectOptions) { option in
                            Text(option.name).tag(option.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }

                GridRow {
                    fieldLabel("周次")
                    VStack(alignment: .leading, spacing: 3) {
                        TextField("如 1-8,10,12-16", text: draft.weeks)
                            .textFieldStyle(.roundedBorder)
                        if let weeksProblem {
                            Text(weeksProblem)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }

                GridRow {
                    fieldLabel("单双周")
                    Picker("单双周", selection: draft.weekParity) {
                        Text("不限").tag(String?.none)
                        Text("单周").tag(String?.some("odd"))
                        Text("双周").tag(String?.some("even"))
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 240)
                }

                GridRow {
                    fieldLabel("教室")
                    TextField(defaultLocation.isEmpty ? "默认教室" : defaultLocation,
                              text: draft.location)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 240)
                }

                GridRow {
                    fieldLabel("连堂")
                    HStack(spacing: 8) {
                        Stepper(value: draft.span, in: 1...spanLimit) {
                            EmptyView()
                        }
                        .labelsHidden()
                        Text(value.span <= 1 ? "不连堂" : "连堂 \(value.span) 节")
                            .font(.callout)
                            .foregroundStyle(value.span <= 1 ? .secondary : .primary)
                    }
                }
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var noSubjectsHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("还没有科目")
                .font(.callout.bold())
            Text("先在课表工具栏的“科目”里创建科目，再回来添加规则。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
    }

    private var emptyDraftHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("这一节没有规则")
                .font(.callout.bold())
            Text("添加规则，或直接点“应用”清空这一节。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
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

    private struct RuleDraft: Identifiable {
        let id = UUID()
        var subject: String
        var weeks: String
        var weekParity: String?
        var location: String
        var span: Int
    }

    private struct SubjectOption: Identifiable {
        let id: String
        let name: String
    }

    private var subjectOptions: [SubjectOption] {
        (model.schedule?.subjects ?? [:])
            .map { SubjectOption(id: $0.key, name: $0.value.name) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var spanLimit: Int {
        max(1, model.maxSpan(slotId: activeSlotId, dayKey: dayKey, week: model.displayWeek))
    }

    private var canApply: Bool {
        drafts.allSatisfy { weeksError($0.weeks) == nil && !$0.subject.isEmpty }
    }

    private func timeEntry(for slotId: String) -> Schedule.TimeEntry? {
        model.timeEntry(slotId: slotId, dayKey: dayKey, week: model.displayWeek)
    }

    private func slotName(for slotId: String) -> String {
        timeEntry(for: slotId)?.name ?? slotId
    }

    private func addDraft() {
        guard let first = subjectOptions.first else { return }
        drafts.append(RuleDraft(subject: first.id, weeks: "1-16", weekParity: nil,
                                location: "", span: 1))
    }

    private func switchTarget(to slotId: String) {
        activeSlotId = slotId
        reloadDrafts()
        onSwitchToBlockStart?(slotId)
    }

    private func reloadDrafts() {
        let rules = model.schedule?.grid[dayKey]?[activeSlotId] ?? []
        drafts = rules.map { rule in
            RuleDraft(subject: rule.subject,
                      weeks: rule.weeks,
                      weekParity: rule.weekParity,
                      location: rule.location ?? "",
                      span: min(max(rule.effectiveSpan, 1), spanLimit))
        }
        applyError = nil
    }

    private func weeksError(_ spec: String) -> String? {
        do {
            _ = try parseWeeksStrict(spec)
            return nil
        } catch {
            return "周次格式非法，示例：1-8,10,12-16"
        }
    }

    private func apply() {
        guard canApply else { return }
        let rules = drafts.map { draft in
            Schedule.Rule(weeks: draft.weeks.trimmingCharacters(in: .whitespacesAndNewlines),
                          weekParity: draft.weekParity,
                          subject: draft.subject,
                          location: draft.location.nilIfBlank,
                          span: draft.span > 1 ? draft.span : nil)
        }
        do {
            try model.setRules(dayKey: dayKey, slotId: activeSlotId, rules: rules)
            dismiss()
        } catch {
            applyError = error.localizedDescription
        }
    }
}
