import Foundation
import HoundCore
import SwiftUI

/// 时间表编辑 sheet：左侧时间表列表、中间时间轴、右侧时间点详情。
///
/// 所有修改先落在本地草稿，只有点击“应用”才通过 `AppModel.replaceTimeLayouts`
/// 写回课表；取消或关闭 sheet 不会影响模型。
struct TimeLayoutEditorView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var layouts: [LayoutDraft] = []
    @State private var defaultLayoutId = ""
    @State private var selectedLayoutId = ""
    @State private var selectedEntryId: String?
    @State private var zoom: Double = 1.0
    @State private var isLoaded = false
    @State private var applyError: String?
    @State private var alertMessage: String?
    @State private var dragOrigin: DragOrigin?

    /// 时间轴基准比例：1 分钟 1.2 pt，再乘以缩放。
    private static let basePointsPerMinute: CGFloat = 1.2
    private static let timeGutterWidth: CGFloat = 46
    private static let timelineVerticalInset: CGFloat = 10
    private static let initialScrollAnchor = "time-layout-editor-initial-scroll"
    private static let initialScrollMinute = 7 * 60 + 30

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider()

            if isLoaded {
                if model.schedule == nil {
                    ContentUnavailableView("课表未加载", systemImage: "clock",
                                           description: Text("加载课表后才能编辑时间表。"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 0) {
                        layoutSidebar
                        Divider()
                        timelinePane
                        Divider()
                        detailPane
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            bottomBar
        }
        .frame(width: 1040, height: 660)
        .onAppear(perform: loadDrafts)
        .onChange(of: selectedLayoutId) { _, _ in
            selectedEntryId = nil
            applyError = nil
        }
        .alert("提示", isPresented: alertBinding) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    // MARK: - 顶部与底部

    private var titleBar: some View {
        HStack(spacing: 10) {
            Text("时间表编辑")
                .font(.title3.bold())
            if isLoaded {
                Text("\(layouts.count) 套时间表")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let layout = selectedLayout {
                Text(layout.name.isEmpty ? "未命名时间表" : layout.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var bottomBar: some View {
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
        .padding(16)
    }

    // MARK: - 左栏：时间表列表

    private var layoutSidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selectedLayoutId) {
                ForEach(sortedLayouts) { layout in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(layout.name.isEmpty ? "未命名时间表" : layout.name)
                                .lineLimit(1)
                            if layout.id == defaultLayoutId {
                                defaultBadge
                            }
                            Spacer(minLength: 0)
                        }
                        Text("\(layout.entries.count) 个时间点")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .tag(layout.id)
                    .contentShape(Rectangle())
                }
            }
            .listStyle(.sidebar)

            Divider()

            VStack(spacing: 6) {
                Button {
                    duplicateSelectedLayout()
                } label: {
                    Label("新建副本", systemImage: "plus.square.on.square")
                        .frame(maxWidth: .infinity)
                }
                .disabled(selectedLayout == nil)
                .help("复制当前时间表，生成一套新的作息")

                Button(role: .destructive) {
                    deleteSelectedLayout()
                } label: {
                    Label("删除", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .disabled(!canDeleteSelectedLayout)
                .help(layoutDeleteHelp)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(10)
        }
        .frame(width: 200)
    }

    private var defaultBadge: some View {
        Text("默认")
            .font(.caption2.bold())
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.accentColor.opacity(0.14), in: Capsule())
    }

    // MARK: - 中栏：时间轴

    private var timelinePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            timelineToolbar
            if let validationMessage {
                validationBanner(validationMessage)
            }
            timeline
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var timelineToolbar: some View {
        HStack(spacing: 8) {
            Button {
                addEntry(kind: .class)
            } label: {
                Label("添加上课", systemImage: "plus")
            }
            .help("在当前选中的时间点后插入 40 分钟上课时段")

            Button {
                addEntry(kind: .break)
            } label: {
                Label("添加课间", systemImage: "cup.and.saucer")
            }
            .help("插入 10 分钟课间；是否打断连堂在右侧配置")

            Spacer(minLength: 8)

            Image(systemName: "minus.magnifyingglass")
                .foregroundStyle(.secondary)
            Slider(value: $zoom, in: 0.8 ... 2.0, step: 0.1)
                .frame(width: 110)
                .help("缩放时间轴（基准 1.2 pt/分钟）")
            Image(systemName: "plus.magnifyingglass")
                .foregroundStyle(.secondary)
            Text("\(Int((zoom * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func validationBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.caption)
        .foregroundStyle(.red)
        .padding(6)
        .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private var timeline: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    timelineContent(width: max(geometry.size.width, 240))
                }
                .onAppear {
                    proxy.scrollTo(Self.initialScrollAnchor, anchor: .top)
                }
            }
        }
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func timelineContent(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: contentHeight)
                .contentShape(Rectangle())
                .onTapGesture { selectedEntryId = nil }

            ForEach(hourMarks, id: \.self) { minute in
                hourRow(minute: minute, width: width)
                    .offset(y: yPosition(for: minute) - 7)
            }

            if let layout = selectedLayout {
                ForEach(displayEntries(layout.entries)) { entry in
                    entryBlock(entry, width: width)
                        .offset(x: Self.timeGutterWidth,
                                y: yPosition(for: entry.startMinutes))
                }
            }

            // 用实际布局而不是 offset 放置滚动锚点，确保 scrollTo 落在 07:30。
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: yPosition(for: Self.initialScrollMinute))
                Color.clear
                    .frame(width: 1, height: 1)
                    .id(Self.initialScrollAnchor)
                Spacer(minLength: 0)
            }
            .frame(width: 1, height: contentHeight, alignment: .top)
        }
        .frame(width: width, height: contentHeight, alignment: .topLeading)
    }

    private func hourRow(minute: Int, width: CGFloat) -> some View {
        HStack(spacing: 5) {
            Text(formatMinutes(minute))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: Self.timeGutterWidth - 10, alignment: .trailing)
            Rectangle()
                .fill(Color.secondary.opacity(0.18))
                .frame(height: 1)
        }
        .frame(width: width)
        .allowsHitTesting(false)
    }

    private func entryBlock(_ entry: EntryDraft, width: CGFloat) -> some View {
        // 10 分钟课间在基准缩放下只有 12pt，用更小的最小高度避免盖住下一节。
        let minHeight: CGFloat = entry.kind == .class ? 20 : 14
        let height = max(minHeight, CGFloat(entry.duration) * pointsPerMinute)
        let blockWidth = max(80, width - Self.timeGutterWidth - 14)
        let isSelected = selectedEntryId == entry.id
        let tint = tintColor(for: entry)

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tint.opacity(isSelected ? 0.30 : 0.15))
                .allowsHitTesting(false)
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isSelected ? Color.accentColor : tint.opacity(0.55),
                              lineWidth: isSelected ? 2 : 1)
                .allowsHitTesting(false)

            entryContent(entry, height: height)
                .frame(width: blockWidth, height: height, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { selectedEntryId = entry.id }
                .highPriorityGesture(entryDragGesture(entryId: entry.id, mode: .move))

            resizeHandle(entryId: entry.id, edge: .start, width: blockWidth,
                         height: height, tint: tint, isSelected: isSelected)
            resizeHandle(entryId: entry.id, edge: .end, width: blockWidth,
                         height: height, tint: tint, isSelected: isSelected)
        }
        .frame(width: blockWidth, height: height, alignment: .topLeading)
    }

    @ViewBuilder
    private func entryContent(_ entry: EntryDraft, height: CGFloat) -> some View {
        if height < 18 {
            // 很短的课间只显示色条，不挤文字。
            Color.clear
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name.isEmpty ? "未命名" : entry.name)
                    .font(.caption.bold())
                    .lineLimit(1)
                if height >= 34 {
                    Text("\(formatMinutes(entry.startMinutes))–\(formatMinutes(entry.endMinutes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
    }

    private func resizeHandle(entryId: String, edge: ResizeEdge, width: CGFloat,
                              height: CGFloat, tint: Color, isSelected: Bool) -> some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
            Capsule()
                .fill(isSelected ? Color.accentColor : tint.opacity(0.65))
                .frame(width: 26, height: 3)
        }
        .frame(width: width, height: min(10, height / 2))
        .contentShape(Rectangle())
        .offset(y: edge == .start ? 0 : height - min(10, height / 2))
        .onTapGesture { selectedEntryId = entryId }
        .highPriorityGesture(entryDragGesture(entryId: entryId,
                                              mode: edge == .start ? .resizeStart : .resizeEnd))
    }

    private func entryDragGesture(entryId: String, mode: DragMode) -> some Gesture {
        // 使用全局坐标：时间块会跟随拖动移动，局部坐标会产生反馈抖动。
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                if dragOrigin?.entryId != entryId || dragOrigin?.mode != mode {
                    guard let current = entry(withId: entryId) else { return }
                    let limits = entryLimits(for: entryId)
                    dragOrigin = DragOrigin(entryId: entryId, mode: mode,
                                            startMinutes: current.startMinutes,
                                            endMinutes: current.endMinutes,
                                            previousEnd: limits.previousEnd,
                                            nextStart: limits.nextStart)
                    selectedEntryId = entryId
                }
                guard let origin = dragOrigin else { return }

                // 拖动过程中按 1 分钟更新，松手时再吸附到 5 分钟，避免逐格跳动。
                let delta = Int((value.translation.height / pointsPerMinute).rounded())
                switch mode {
                case .move:
                    let duration = origin.endMinutes - origin.startMinutes
                    let lower = max(0, origin.previousEnd)
                    let upper = max(lower, min(1440 - duration,
                                               origin.nextStart - duration))
                    let newStart = clamp(origin.startMinutes + delta, lower, upper)
                    updateEntry(id: entryId) {
                        $0.startMinutes = newStart
                        $0.endMinutes = newStart + duration
                    }
                case .resizeStart:
                    let upper = origin.endMinutes - 5
                    let lower = min(max(0, origin.previousEnd), upper)
                    let newStart = clamp(origin.startMinutes + delta,
                                         lower, max(lower, upper))
                    updateEntry(id: entryId) { $0.startMinutes = newStart }
                case .resizeEnd:
                    let lower = origin.startMinutes + 5
                    let upper = max(lower, min(1440, origin.nextStart))
                    let newEnd = clamp(origin.endMinutes + delta, lower, upper)
                    updateEntry(id: entryId) { $0.endMinutes = newEnd }
                }
            }
            .onEnded { _ in
                if let origin = dragOrigin {
                    finalizeDrag(origin)
                }
                dragOrigin = nil
                normalizeEntries()
            }
    }

    /// 松手时把最终位置吸附到 5 分钟，并再次按拖动开始时的邻居边界 clamp。
    private func finalizeDrag(_ origin: DragOrigin) {
        guard let current = entry(withId: origin.entryId) else { return }
        switch origin.mode {
        case .move:
            let duration = origin.endMinutes - origin.startMinutes
            let lower = max(0, origin.previousEnd)
            let upper = max(lower, min(1440 - duration, origin.nextStart - duration))
            let newStart = clamp(snapped(current.startMinutes), lower, upper)
            updateEntry(id: origin.entryId) {
                $0.startMinutes = newStart
                $0.endMinutes = newStart + duration
            }
        case .resizeStart:
            let upper = origin.endMinutes - 5
            let lower = min(max(0, origin.previousEnd), upper)
            let newStart = clamp(snapped(current.startMinutes), lower, max(lower, upper))
            updateEntry(id: origin.entryId) { $0.startMinutes = newStart }
        case .resizeEnd:
            let lower = origin.startMinutes + 5
            let upper = max(lower, min(1440, origin.nextStart))
            let newEnd = clamp(snapped(current.endMinutes), lower, upper)
            updateEntry(id: origin.entryId) { $0.endMinutes = newEnd }
        }
    }

    // MARK: - 右栏：详情

    @ViewBuilder
    private var detailPane: some View {
        Group {
            if let entry = selectedEntry {
                entryDetail(entry)
            } else if selectedLayout != nil {
                layoutDetail
            } else {
                ContentUnavailableView("没有时间表", systemImage: "clock",
                                       description: Text("新建一套时间表后即可编辑。"))
            }
        }
        .frame(width: 280)
    }

    private func entryDetail(_ entry: EntryDraft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.kind.detailTitle)
                    .font(.headline)
                Spacer(minLength: 4)
                Text(entry.id)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            Form {
                Section("名称") {
                    TextField("名称", text: entryNameBinding)
                }

                Section("类型") {
                    Picker("类型", selection: entryKindBinding) {
                        ForEach(EntryKind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                }

                if entry.kind == .break {
                    Section("连堂") {
                        Toggle("打断连堂", isOn: interruptsSpanBinding)
                        Text(entry.interruptsSpan
                             ? "跨越它的连堂规则需要拆开或调整。"
                             : "跨越它的连堂会显示为连续块。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("时间") {
                    LabeledContent("开始") {
                        DatePicker("开始", selection: startDateBinding,
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                    LabeledContent("结束") {
                        DatePicker("结束", selection: endDateBinding,
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                    LabeledContent("时长") {
                        Text("\(entry.duration) 分钟")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        deleteSelectedEntry()
                    } label: {
                        Label("删除时间点", systemImage: "trash")
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private var layoutDetail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("时间表详情")
                    .font(.headline)
                Spacer()
                if selectedLayoutId == defaultLayoutId {
                    defaultBadge
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            Form {
                Section("名称") {
                    TextField("名称", text: layoutNameBinding)
                }

                Section("默认时间表") {
                    if selectedLayoutId == defaultLayoutId {
                        Label("当前为默认时间表", systemImage: "star.fill")
                            .foregroundStyle(Color.accentColor)
                    } else {
                        Button("设为默认") { setSelectedLayoutAsDefault() }
                            .buttonStyle(.bordered)
                    }
                    if let layout = selectedLayout {
                        let hidden = hiddenRuleCount(for: layout)
                        Text(hiddenNotice(hidden,
                                          isDefault: layout.id == defaultLayoutId))
                            .font(.caption)
                            .foregroundStyle(hidden == 0 ? Color.secondary : Color.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Section("时间点") {
                    LabeledContent("数量") {
                        Text("\(selectedLayout?.entries.count ?? 0) 个")
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("标识") {
                        Text(selectedLayoutId)
                            .monospaced()
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        deleteSelectedLayout()
                    } label: {
                        Label("删除这套时间表", systemImage: "trash")
                    }
                    .disabled(!canDeleteSelectedLayout)
                    if !canDeleteSelectedLayout {
                        Text(layoutDeleteHelp)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func hiddenNotice(_ count: Int, isDefault: Bool) -> String {
        if isDefault {
            return count == 0
                ? "当前默认时间表覆盖了所有课程规则。"
                : "当前有 \(count) 条课程规则因时间点不存在而隐藏。"
        }
        return count == 0
            ? "设为默认后，现有课程规则都能找到对应的时间点。"
            : "设为默认后，有 \(count) 条课程规则因时间点不存在而隐藏。"
    }

    // MARK: - 草稿绑定

    private var layoutNameBinding: Binding<String> {
        Binding(
            get: { selectedLayout?.name ?? "" },
            set: { newValue in
                guard let index = currentLayoutIndex else { return }
                layouts[index].name = newValue
            }
        )
    }

    private var entryNameBinding: Binding<String> {
        Binding(
            get: { selectedEntry?.name ?? "" },
            set: { newValue in
                guard let id = selectedEntryId else { return }
                updateEntry(id: id) { $0.name = newValue }
            }
        )
    }

    private var entryKindBinding: Binding<EntryKind> {
        Binding(
            get: { selectedEntry?.kind ?? .class },
            set: { changeKind(to: $0) }
        )
    }

    private var startDateBinding: Binding<Date> {
        Binding(
            get: { date(fromMinutes: selectedEntry?.startMinutes ?? 8 * 60) },
            set: { setEntryStart(minutes(from: $0)) }
        )
    }

    private var endDateBinding: Binding<Date> {
        Binding(
            get: { date(fromMinutes: selectedEntry?.endMinutes ?? 8 * 60 + 40) },
            set: { setEntryEnd(minutes(from: $0)) }
        )
    }

    private var interruptsSpanBinding: Binding<Bool> {
        Binding(
            get: { selectedEntry?.interruptsSpan ?? true },
            set: { newValue in
                guard let id = selectedEntryId else { return }
                updateEntry(id: id) { $0.interruptsSpan = newValue }
            }
        )
    }

    // MARK: - 派生数据

    private var sortedLayouts: [LayoutDraft] {
        layouts.sorted(by: layoutOrder)
    }

    private var currentLayoutIndex: Int? {
        layouts.firstIndex { $0.id == selectedLayoutId }
    }

    private var selectedLayout: LayoutDraft? {
        guard let index = currentLayoutIndex else { return nil }
        return layouts[index]
    }

    private var selectedEntry: EntryDraft? {
        guard let id = selectedEntryId else { return nil }
        return selectedLayout?.entries.first { $0.id == id }
    }

    private var canApply: Bool {
        isLoaded && model.schedule != nil && validationMessage == nil
    }

    private var canDeleteSelectedLayout: Bool {
        selectedLayout != nil && layouts.count > 1 && selectedLayoutId != defaultLayoutId
    }

    private var layoutDeleteHelp: String {
        if layouts.count <= 1 {
            return "至少保留一套时间表"
        }
        if selectedLayoutId == defaultLayoutId {
            return "默认时间表不能删除，请先把另一套设为默认"
        }
        return "删除当前选择的时间表"
    }

    private var pointsPerMinute: CGFloat {
        Self.basePointsPerMinute * CGFloat(zoom)
    }

    private var rangeStart: Int {
        guard let earliest = selectedLayout?.entries.map(\.startMinutes).min() else {
            return 6 * 60
        }
        return min(6 * 60, (earliest / 60) * 60)
    }

    private var rangeEnd: Int {
        guard let latest = selectedLayout?.entries.map(\.endMinutes).max() else {
            return 23 * 60
        }
        return max(23 * 60, min(24 * 60, ((latest + 59) / 60) * 60))
    }

    private var totalHeight: CGFloat {
        CGFloat(rangeEnd - rangeStart) * pointsPerMinute
    }

    private var contentHeight: CGFloat {
        totalHeight + Self.timelineVerticalInset * 2
    }

    private var hourMarks: [Int] {
        var marks: [Int] = []
        var minute = rangeStart
        while minute <= rangeEnd {
            marks.append(minute)
            minute += 60
        }
        return marks
    }

    private var validationMessage: String? {
        guard model.schedule != nil, let candidate = candidateSchedule() else {
            return "课表尚未加载"
        }
        do {
            try validateSchedule(candidate)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )
    }

    private func layoutOrder(_ lhs: LayoutDraft, _ rhs: LayoutDraft) -> Bool {
        let result = lhs.name.localizedStandardCompare(rhs.name)
        if result == .orderedSame {
            return lhs.id < rhs.id
        }
        return result == .orderedAscending
    }

    private func yPosition(for minutes: Int) -> CGFloat {
        Self.timelineVerticalInset + CGFloat(minutes - rangeStart) * pointsPerMinute
    }

    private func displayEntries(_ entries: [EntryDraft]) -> [EntryDraft] {
        entries.sorted { lhs, rhs in
            if lhs.id == selectedEntryId { return false }
            if rhs.id == selectedEntryId { return true }
            if lhs.startMinutes != rhs.startMinutes {
                return lhs.startMinutes < rhs.startMinutes
            }
            return lhs.id < rhs.id
        }
    }

    private func tintColor(for entry: EntryDraft) -> Color {
        switch entry.kind {
        case .class:
            return .blue
        case .break:
            return entry.interruptsSpan ? .orange : .gray
        }
    }

    private func hiddenRuleCount(for layout: LayoutDraft) -> Int {
        guard let schedule = model.schedule else { return 0 }
        let classIds = Set(layout.entries.filter { $0.kind == .class }.map(\.id))
        var count = 0
        for cells in schedule.grid.values {
            for (slotId, rules) in cells where !classIds.contains(slotId) {
                count += rules.count
            }
        }
        return count
    }

    private func candidateSchedule() -> Schedule? {
        guard var candidate = model.schedule else { return nil }
        candidate.timeLayouts = makeTimeLayouts()
        candidate.meta.defaultTimeLayout = defaultLayoutId
        return candidate
    }

    private func makeTimeLayouts() -> [String: Schedule.TimeLayout] {
        var result: [String: Schedule.TimeLayout] = [:]
        for layout in layouts {
            result[layout.id] = Schedule.TimeLayout(
                name: layout.name,
                entries: stableSorted(layout.entries).map(makeTimeEntry)
            )
        }
        return result
    }

    private func makeTimeEntry(_ draft: EntryDraft) -> Schedule.TimeEntry {
        Schedule.TimeEntry(
            id: draft.id,
            name: draft.name,
            type: draft.kind.scheduleType,
            start: formatMinutes(draft.startMinutes),
            end: formatMinutes(draft.endMinutes),
            interruptsSpan: draft.kind == .break ? draft.interruptsSpan : nil
        )
    }

    // MARK: - 草稿操作

    private func loadDrafts() {
        guard !isLoaded else { return }
        if let schedule = model.schedule {
            layouts = schedule.timeLayouts.map { id, layout in
                LayoutDraft(id: id, name: layout.name,
                            entries: layout.entries.map(EntryDraft.init))
            }
            defaultLayoutId = schedule.meta.defaultTimeLayout
            if layouts.contains(where: { $0.id == defaultLayoutId }) {
                selectedLayoutId = defaultLayoutId
            } else {
                selectedLayoutId = sortedLayouts.first?.id ?? ""
            }
        }
        isLoaded = true
    }

    private func duplicateSelectedLayout() {
        guard let source = selectedLayout else { return }
        let usedIds = Set(layouts.map(\.id))
        var number = 1
        while usedIds.contains("layout-\(number)") {
            number += 1
        }
        let baseName = source.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let copy = LayoutDraft(id: "layout-\(number)",
                               name: baseName.isEmpty ? "未命名副本" : "\(baseName) 副本",
                               entries: source.entries)
        layouts.append(copy)
        selectedLayoutId = copy.id
        selectedEntryId = nil
        applyError = nil
    }

    private func deleteSelectedLayout() {
        guard canDeleteSelectedLayout, let index = currentLayoutIndex else { return }
        layouts.remove(at: index)
        selectedLayoutId = sortedLayouts.first?.id ?? ""
        selectedEntryId = nil
        applyError = nil
    }

    private func setSelectedLayoutAsDefault() {
        guard selectedLayout != nil else { return }
        defaultLayoutId = selectedLayoutId
        applyError = nil
    }

    private func addEntry(kind: EntryKind) {
        guard let layoutIndex = currentLayoutIndex else { return }
        let duration = kind == .class ? 40 : 10
        var entries = stableSorted(layouts[layoutIndex].entries)
        var startMinutes: Int?
        var insertIndex = entries.count

        if entries.isEmpty {
            startMinutes = 8 * 60
            insertIndex = 0
        } else if let selectedEntryId,
                  let selectedIndex = entries.firstIndex(where: { $0.id == selectedEntryId }) {
            let selected = entries[selectedIndex]
            let nextStart = selectedIndex + 1 < entries.count
                ? entries[selectedIndex + 1].startMinutes
                : 1440
            if selected.endMinutes + duration <= nextStart,
               selected.endMinutes + duration <= 1440 {
                startMinutes = selected.endMinutes
                insertIndex = selectedIndex + 1
            }
        }

        if startMinutes == nil {
            guard let last = entries.last, last.endMinutes + duration <= 1440 else {
                alertMessage = "时间轴已排到 24:00，无法继续添加时间点。"
                return
            }
            startMinutes = last.endMinutes
            insertIndex = entries.count
        }

        guard let start = startMinutes else { return }
        let identity = nextEntryIdentity(kind: kind)
        let entry = EntryDraft(
            id: identity.id,
            name: kind == .class ? "第\(identity.number)节" : kind.label,
            kind: kind,
            startMinutes: start,
            endMinutes: start + duration,
            interruptsSpan: kind == .break ? false : true
        )
        entries.insert(entry, at: min(insertIndex, entries.count))
        layouts[layoutIndex].entries = entries
        selectedEntryId = entry.id
        applyError = nil
    }

    private func nextEntryIdentity(kind: EntryKind) -> (id: String, number: Int) {
        let prefix = kind == .class ? "p" : "break"
        let usedIds = Set(layouts.flatMap { $0.entries.map(\.id) })
        var number = 1
        while usedIds.contains("\(prefix)\(number)") {
            number += 1
        }
        return ("\(prefix)\(number)", number)
    }

    private func changeKind(to newKind: EntryKind) {
        guard let entry = selectedEntry, let id = selectedEntryId,
              entry.kind != newKind else { return }
        if entry.kind == .class && newKind == .break {
            let count = model.referenceCount(forEntryId: id)
            guard count == 0 else {
                alertMessage = "该时间点有 \(count) 条课程规则，请先在课表中清空，再改为课间。"
                return
            }
        }
        updateEntry(id: id) { draft in
            draft.kind = newKind
            if newKind == .break {
                draft.name = "课间"
                draft.interruptsSpan = false
            }
        }
        normalizeEntries()
        applyError = nil
    }

    private func deleteSelectedEntry() {
        guard let id = selectedEntryId else { return }
        let count = model.referenceCount(forEntryId: id)
        guard count == 0 else {
            alertMessage = "该时间点有 \(count) 条课程规则，请先在课表中清空。"
            return
        }
        guard let layoutIndex = currentLayoutIndex else { return }
        layouts[layoutIndex].entries.removeAll { $0.id == id }
        selectedEntryId = nil
        applyError = nil
    }

    /// DatePicker 输入路径：允许开始时间落在任意分钟（>= 0），保持原时长并按开始时间重排。
    /// 与后一个时间点重叠时把结束收到后者开始，至少保留 1 分钟；
    /// 拖动路径不经过这里，仍沿用原来的邻居边界限制。
    private func setEntryStart(_ rawMinutes: Int) {
        guard let id = selectedEntryId, let layout = selectedLayout else { return }

        let ranges = layout.entries.map {
            TimePointRange(id: $0.id, startMinutes: $0.startMinutes, endMinutes: $0.endMinutes)
        }
        let retimed = retimedTimePoints(ranges, changeStartOf: id, to: rawMinutes)
        guard let updated = retimed.first(where: { $0.id == id }) else { return }

        // 只更新这一条的起止，不在此刻重排底层数组。
        // 输入过程中重排会让 DatePicker 所在的视图重建，导致焦点丢失、连数字都输不进去。
        updateEntry(id: id) {
            $0.startMinutes = updated.startMinutes
            $0.endMinutes = updated.endMinutes
        }
    }

    private func setEntryEnd(_ rawMinutes: Int) {
        guard let entry = selectedEntry, let id = selectedEntryId else { return }
        let limits = entryLimits(for: id)
        let lower = entry.startMinutes + 5
        let upper = max(lower, min(1440, limits.nextStart))
        let newEnd = clamp(snapped(rawMinutes), lower, upper)
        updateEntry(id: id) { $0.endMinutes = newEnd }
    }

    private func updateEntry(id: String, _ transform: (inout EntryDraft) -> Void) {
        guard let layoutIndex = currentLayoutIndex,
              let entryIndex = layouts[layoutIndex].entries.firstIndex(where: { $0.id == id })
        else { return }
        transform(&layouts[layoutIndex].entries[entryIndex])
    }

    private func entry(withId id: String) -> EntryDraft? {
        selectedLayout?.entries.first { $0.id == id }
    }

    private func entryLimits(for id: String) -> (previousEnd: Int, nextStart: Int) {
        guard let layout = selectedLayout else { return (0, 1440) }
        let ordered = stableSorted(layout.entries)
        guard let index = ordered.firstIndex(where: { $0.id == id }) else {
            return (0, 1440)
        }
        return (
            index > 0 ? ordered[index - 1].endMinutes : 0,
            index + 1 < ordered.count ? ordered[index + 1].startMinutes : 1440
        )
    }

    private func normalizeEntries() {
        guard let index = currentLayoutIndex else { return }
        layouts[index].entries = stableSorted(layouts[index].entries)
    }

    private func stableSorted(_ entries: [EntryDraft]) -> [EntryDraft] {
        entries.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.startMinutes != rhs.element.startMinutes {
                    return lhs.element.startMinutes < rhs.element.startMinutes
                }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
    }

    private func snapped(_ minutes: Int) -> Int {
        Int((Double(minutes) / 5.0).rounded()) * 5
    }

    private func clamp(_ value: Int, _ lower: Int, _ upper: Int) -> Int {
        min(max(value, lower), upper)
    }

    private func date(fromMinutes minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60,
                              second: 0, of: Date()) ?? Date()
    }

    private func minutes(from date: Date) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    private func apply() {
        guard canApply else { return }
        do {
            try model.replaceTimeLayouts(makeTimeLayouts(),
                                         defaultLayoutId: defaultLayoutId)
            dismiss()
        } catch {
            applyError = error.localizedDescription
        }
    }

    // MARK: - 草稿类型

    private enum EntryKind: String, CaseIterable, Identifiable, Hashable {
        case `class`
        case `break`

        var id: String { rawValue }

        var label: String {
            switch self {
            case .class: return "上课"
            case .break: return "课间"
            }
        }

        var detailTitle: String {
            switch self {
            case .class: return "上课时间点"
            case .break: return "课间时间点"
            }
        }

        var isBreak: Bool { self == .break }

        var scheduleType: Schedule.TimeEntryType {
            switch self {
            case .class: return .`class`
            case .break: return .`break`
            }
        }
    }

    private struct EntryDraft: Identifiable {
        let id: String
        var name: String
        var kind: EntryKind
        var startMinutes: Int
        var endMinutes: Int
        /// 仅课间有意义：是否打断跨越它的连堂。
        var interruptsSpan: Bool

        var duration: Int {
            max(0, endMinutes - startMinutes)
        }

        init(id: String, name: String, kind: EntryKind,
             startMinutes: Int, endMinutes: Int, interruptsSpan: Bool) {
            self.id = id
            self.name = name
            self.kind = kind
            self.startMinutes = startMinutes
            self.endMinutes = endMinutes
            self.interruptsSpan = interruptsSpan
        }

        init(_ entry: Schedule.TimeEntry) {
            id = entry.id
            name = entry.name
            kind = entry.type == .`class` ? .class : .break
            let start = minutesOfDay(entry.start) ?? 8 * 60
            startMinutes = start
            endMinutes = max(start + 5, minutesOfDay(entry.end) ?? start + 45)
            interruptsSpan = entry.interruptsSpan ?? true
        }
    }

    private struct LayoutDraft: Identifiable {
        let id: String
        var name: String
        var entries: [EntryDraft]
    }

    private enum DragMode: Equatable {
        case move
        case resizeStart
        case resizeEnd
    }

    private enum ResizeEdge {
        case start
        case end
    }

    private struct DragOrigin {
        let entryId: String
        let mode: DragMode
        let startMinutes: Int
        let endMinutes: Int
        /// 拖动开始时的邻居边界，拖动过程中保持不变，避免顺序变化导致来回夹取。
        let previousEnd: Int
        let nextStart: Int
    }
}

/// 把自午夜起的分钟数格式化为 "HH:MM"；1440 显示为 "24:00"。
private func formatMinutes(_ minutes: Int) -> String {
    let clamped = max(0, minutes)
    return String(format: "%02d:%02d", clamped / 60, clamped % 60)
}
