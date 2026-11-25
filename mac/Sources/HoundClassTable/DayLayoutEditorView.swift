import Foundation
import HoundCore
import SwiftUI

/// 打开按星期时间表编辑 sheet 的上下文。
struct DayLayoutEditContext: Identifiable, Equatable {
    let dayKey: String
    let week: Int

    var id: String { "\(dayKey)/\(week)" }
}

/// 编辑某一天使用哪套时间表：维护 `dayLayouts[dayKey]` 的规则数组。
///
/// 所有修改先落在本地草稿，只有点击“应用”才通过 `AppModel.replaceDayLayouts`
/// 写回课表；取消或关闭 sheet 不会影响模型。
struct DayLayoutEditorView: View {
    @ObservedObject var model: AppModel
    let dayKey: String
    let week: Int

    @Environment(\.dismiss) private var dismiss

    @State private var drafts: [RuleDraft] = []
    @State private var applyError: String?

    private struct RuleDraft: Identifiable {
        let id = UUID()
        var weeks: String
        var weekParity: String?
        var layout: String
    }

    private struct LayoutOption: Identifiable {
        let id: String
        let name: String
        let isDefault: Bool
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            effectiveBanner
            Divider()
            ruleListHeader
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if drafts.isEmpty {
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
        .frame(width: 560, height: 500)
        .onAppear(perform: reloadDrafts)
    }

    // MARK: - 顶部

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(weekdayLabel(for: dayKey)) 的时间表")
                .font(.title3.bold())
            Text("第 \(week) 周 · 规则按从上到下的顺序匹配，第一条命中的生效")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var effectiveBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
            Text("当前第 \(week) 周生效：\(effectiveLayoutName)")
                .font(.callout.bold())
            if effectiveLayoutId == defaultLayoutId {
                Text("默认")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.quaternary.opacity(0.6), in: Capsule())
            }
            Spacer()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    private var ruleListHeader: some View {
        HStack {
            Text("时间表规则")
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
            .disabled(!canAddDraft)
        }
    }

    // MARK: - 规则卡片

    private func ruleCard(draft: Binding<RuleDraft>) -> some View {
        let value = draft.wrappedValue
        let weeksProblem = weeksError(value.weeks)
        let index = (drafts.firstIndex { $0.id == value.id } ?? 0) + 1

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("规则 \(index)")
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
                    fieldLabel("周次")
                        .gridColumnAlignment(.trailing)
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
                    fieldLabel("时间表")
                    Picker("时间表", selection: draft.layout) {
                        if !layoutOptions.contains(where: { $0.id == value.layout }) {
                            Text(value.layout).tag(value.layout)
                        }
                        ForEach(layoutOptions) { option in
                            Text(option.isDefault ? "\(option.name)（默认）" : option.name)
                                .tag(option.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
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

    private var emptyDraftHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("这一天没有配置规则")
                .font(.callout.bold())
            Text("没有规则或没有命中时，使用\(defaultLayoutDescription)。")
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

    private var layoutOptions: [LayoutOption] {
        guard let schedule = model.schedule else { return [] }
        return schedule.timeLayouts
            .map { id, layout in
                LayoutOption(id: id, name: layout.name,
                             isDefault: id == schedule.meta.defaultTimeLayout)
            }
            .sorted { lhs, rhs in
                let result = lhs.name.localizedStandardCompare(rhs.name)
                if result == .orderedSame {
                    return lhs.id < rhs.id
                }
                return result == .orderedAscending
            }
    }

    private var defaultLayoutId: String {
        model.schedule?.meta.defaultTimeLayout ?? ""
    }

    private var defaultLayoutDescription: String {
        guard let schedule = model.schedule else { return "默认时间表" }
        let name = schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.name
            ?? schedule.meta.defaultTimeLayout
        return "默认时间表「\(name)」"
    }

    /// 草稿按顺序求值得到的生效 layout，与 `HoundCore.layoutId` 的匹配规则一致。
    private var effectiveLayoutId: String {
        for draft in drafts {
            let matchesWeek = parseWeeks(draft.weeks).contains(where: { $0.contains(week) })
            guard matchesWeek, parityMatches(draft.weekParity, week: week) else { continue }
            return draft.layout
        }
        return defaultLayoutId
    }

    private var effectiveLayoutName: String {
        guard let schedule = model.schedule else { return "未加载课表" }
        return schedule.timeLayouts[effectiveLayoutId]?.name ?? effectiveLayoutId
    }

    private var canAddDraft: Bool {
        model.schedule != nil && !layoutOptions.isEmpty
    }

    private var canApply: Bool {
        guard let schedule = model.schedule else { return false }
        return drafts.allSatisfy { draft in
            weeksError(draft.weeks) == nil && schedule.timeLayouts[draft.layout] != nil
        }
    }

    private func addDraft() {
        guard let schedule = model.schedule else { return }
        let currentLayoutId = model.layoutId(for: dayKey, week: week)
        let fallback = layoutOptions.first?.id ?? ""
        let layout = schedule.timeLayouts[currentLayoutId] != nil ? currentLayoutId : fallback
        drafts.append(RuleDraft(weeks: "\(week)", weekParity: nil, layout: layout))
        applyError = nil
    }

    private func reloadDrafts() {
        let rules = model.schedule?.dayLayouts[dayKey] ?? []
        drafts = rules.map { rule in
            RuleDraft(weeks: rule.weeks,
                      weekParity: rule.weekParity,
                      layout: rule.layout)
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
        guard canApply, let schedule = model.schedule else { return }

        var rules: [Schedule.DayLayoutRule] = []
        for draft in drafts {
            let weeks = draft.weeks.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                _ = try parseWeeksStrict(weeks)
            } catch {
                applyError = "周次格式非法，示例：1-8,10,12-16"
                return
            }
            guard schedule.timeLayouts[draft.layout] != nil else {
                applyError = "时间表 \(draft.layout) 不存在"
                return
            }
            rules.append(Schedule.DayLayoutRule(weeks: weeks,
                                                weekParity: draft.weekParity,
                                                layout: draft.layout))
        }

        do {
            try model.replaceDayLayouts(dayKey: dayKey, rules: rules)
            dismiss()
        } catch {
            applyError = error.localizedDescription
        }
    }
}
