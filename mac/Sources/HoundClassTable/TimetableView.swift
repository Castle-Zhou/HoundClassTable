import AppKit
import Foundation
import HoundCore
import SwiftUI

/// 课表网格：星期 × 节次，按每天生效的时间表渲染，当前课高亮。
/// 支持切换查看周次，点击格子编辑课程，点击星期标题编辑当天的时间表规则。
struct TimetableView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pager: WeekPager
    @Environment(\.colorScheme) private var colorScheme

    @State private var editingCell: CellEditContext?
    @State private var editingDayLayout: DayLayoutEditContext?
    @State private var showingSubjectManager = false
    @State private var showingTimeLayoutEditor = false
    @State private var showingQuickSchedule = false
    @State private var showingScheduleLibrary = false
    @State private var confirmingDiscard = false
    @State private var hoveredCell: String?

    private static let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    private var todayKey: String {
        ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
    }

    // MARK: - 视觉基底

    private var canvasColor: Color {
        colorScheme == .dark
            ? Color(red: 0.094, green: 0.094, blue: 0.094)
            : Color(red: 0.965, green: 0.965, blue: 0.965)
    }

    private var panelColor: Color {
        colorScheme == .dark
            ? Color(red: 0.137, green: 0.137, blue: 0.137)
            : .white
    }

    private var hairlineColor: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.065)
    }

    private var todayTint: Color {
        Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.07)
    }

    private var panelStroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    private var panelShadow: Color {
        colorScheme == .dark ? Color.black.opacity(0.22) : Color.black.opacity(0.05)
    }

    private var hoverFill: Color {
        Color.primary.opacity(colorScheme == .dark ? 0.05 : 0.035)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.externalChangeDetected {
                externalChangeBanner
            }
            if let error = model.loadError {
                errorBanner(error)
            }
            if let saveError = model.saveError {
                saveErrorBanner(saveError)
            }
            nowBanner
            weekPagerView
        }
        .padding(16)
        .frame(minWidth: 900, maxWidth: .infinity,
               minHeight: 560, maxHeight: .infinity, alignment: .topLeading)
        .background(canvasColor)
        .navigationTitle(model.schedule?.meta.name ?? "HoundClassTable")
        .sheet(item: $editingCell) { context in
            CellEditorView(model: model, dayKey: context.dayKey, slotId: context.slotId) { slotId in
                editingCell = CellEditContext(dayKey: context.dayKey, slotId: slotId)
            }
        }
        .sheet(item: $editingDayLayout) { context in
            DayLayoutEditorView(model: model, dayKey: context.dayKey, week: context.week)
        }
        .confirmationDialog("放弃修改", isPresented: $confirmingDiscard,
                            titleVisibility: .visible) {
            Button("放弃修改", role: .destructive) {
                model.reloadDiscardingChanges()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将丢弃当前未保存的修改，恢复为磁盘上的课表。")
        }
        .alert("文件已在磁盘上修改", isPresented: saveConflictBinding) {
            Button("覆盖保存", role: .destructive) { model.forceSave() }
            Button("重新加载") { model.reloadDiscardingChanges() }
            Button("取消", role: .cancel) { model.cancelSaveConflict() }
        } message: {
            Text("保存前检测到磁盘上的课表文件已被其他程序修改。"
                + "覆盖保存会丢弃磁盘上的改动；重新加载会丢弃当前未保存的修改。")
        }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.schedule?.meta.name ?? "未加载课表")
                    .font(.title2.bold())
                if let start = model.schedule?.meta.semesterStart {
                    Text("学期起始 \(start)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            saveControls

            if model.displayWeek != model.currentWeek {
                Button("回到本周") { model.backToCurrentWeek() }
                    .buttonStyle(.bordered)
            }

            weekNavigator
        }
    }

    /// 保存按钮 + 未保存标记 + 科目管理入口。
    private var saveControls: some View {
        HStack(spacing: 8) {
            if model.isDirty {
                Text("未保存")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(.orange.opacity(0.15), in: Capsule())
            }

            if model.isDirty {
                Button {
                    model.save()
                } label: {
                    Label("保存", systemImage: "externaldrive")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .help("保存课表文件")
            } else {
                Button {
                    model.save()
                } label: {
                    Label("保存", systemImage: "externaldrive")
                }
                .buttonStyle(.bordered)
                .disabled(true)
                .help("没有未保存的修改")
            }

            if model.isDirty {
                Button {
                    confirmingDiscard = true
                } label: {
                    Label("放弃", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .help("丢弃未保存的修改，恢复为磁盘上的课表")
            }

            Button {
                showingScheduleLibrary = true
            } label: {
                Label("课表", systemImage: "rectangle.stack")
            }
            .buttonStyle(.bordered)
            .help("切换或导入课表")
            .sheet(isPresented: $showingScheduleLibrary) {
                ScheduleLibraryView(model: model)
            }

            Button {
                showingQuickSchedule = true
            } label: {
                Label("快速排课", systemImage: "bolt.fill")
            }
            .buttonStyle(.bordered)
            .help("按星期与周次批量排课")
            .sheet(isPresented: $showingQuickSchedule) {
                QuickScheduleView(model: model)
            }

            Button {
                showingSubjectManager = true
            } label: {
                Label("科目", systemImage: "square.stack.3d.up")
            }
            .buttonStyle(.bordered)
            .sheet(isPresented: $showingSubjectManager) {
                SubjectManagerView(model: model)
            }

            Button {
                showingTimeLayoutEditor = true
            } label: {
                Label("时间表", systemImage: "clock")
            }
            .buttonStyle(.bordered)
            .sheet(isPresented: $showingTimeLayoutEditor) {
                TimeLayoutEditorView(model: model)
            }
        }
    }

    private var weekNavigator: some View {
        HStack(spacing: 4) {
            Button {
                pager.goToPreviousWeek()
            } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(model.displayWeek <= 1 || pager.isAnimating || pager.isDragging)

            Text("第 \(model.displayWeek) 周")
                .font(.headline.monospacedDigit())
                .frame(minWidth: 76)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.2), value: model.displayWeek)

            Button {
                pager.goToNextWeek()
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(model.displayWeek >= model.maxWeek || pager.isAnimating || pager.isDragging)
        }
        .buttonStyle(.bordered)
    }

    private var externalChangeBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(.orange)
            Text("课表文件已被外部修改，当前显示的是未保存的内存版本。")
                .font(.callout)
            Spacer()
            Button("重新加载") { model.reloadDiscardingChanges() }
                .help("丢弃当前修改，按磁盘内容重新加载")
            Button("保留我的修改") { model.dismissExternalChange() }
                .buttonStyle(.borderedProminent)
                .help("保留内存修改，稍后可覆盖保存")
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private var saveConflictBinding: Binding<Bool> {
        Binding(
            get: { model.pendingSaveConflict },
            set: { presented in
                if !presented { model.cancelSaveConflict() }
            }
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
            Spacer()
            Button("重新加载") { model.reload() }
                .buttonStyle(.link)
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func saveErrorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
            Spacer()
        }
        .padding(8)
        .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private var nowBanner: some View {
        let now = AppModel.currentMinuteOfDay()
        let current = model.now?.current
        let currentBlock = current.flatMap { todayBlock(for: $0) }
        let currentBreak = model.now?.currentBreak
        let next = model.now?.next
        let nextBlock = next.flatMap { todayBlock(for: $0) }

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let current, let block = currentBlock {
                    Circle()
                        .fill(color(for: current).gradient)
                        .frame(width: 8, height: 8)
                    Text("正在上")
                        .font(.callout.bold())
                    Text(block.title)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(block.subject?.name ?? block.entry.subject)
                        .font(.callout)
                    if let location = block.entry.location, !location.isEmpty {
                        Text(location)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("还剩 \(formatDuration(max(0, block.endMinutes - now)))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if let current {
                    Circle()
                        .fill(color(for: current).gradient)
                        .frame(width: 8, height: 8)
                    Text("正在上")
                        .font(.callout.bold())
                    Text(entryDescription(current, includeTime: true))
                        .font(.callout)
                    Spacer()
                } else if let currentBreak {
                    Image(systemName: "cup.and.saucer")
                        .foregroundStyle(.secondary)
                    Text(currentBreak.displayTitle)
                        .font(.callout.bold())
                    Text("\(currentBreak.name) · \(currentBreak.start)–\(currentBreak.end)")
                        .font(.callout)
                    Spacer()
                    if let end = minutesOfDay(currentBreak.end) {
                        Text("还有 \(formatDuration(max(0, end - now)))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                } else if let block = nextBlock {
                    Image(systemName: "arrow.right.circle")
                        .foregroundStyle(.secondary)
                    Text("下一节")
                        .font(.callout.bold())
                    Text(block.title)
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(block.subject?.name ?? block.entry.subject)
                        .font(.callout)
                    if let location = block.entry.location, !location.isEmpty {
                        Text(location)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("还有 \(formatDuration(max(0, block.startMinutes - now)))")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if let next {
                    Image(systemName: "arrow.right.circle")
                        .foregroundStyle(.secondary)
                    Text("下一节")
                        .font(.callout.bold())
                    Text(entryDescription(next, includeTime: true))
                        .font(.callout)
                    Spacer()
                } else {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.secondary)
                    Text("今天没有课了")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            if let block = currentBlock {
                CourseProgressBar(
                    block: block,
                    nowMinutes: now,
                    tint: color(for: block.entry)
                )
                HStack {
                    Text("\(block.start) 上课")
                    Spacer()
                    Text("已上 \(formatDuration(max(0, now - block.startMinutes)))")
                    Spacer()
                    Text("\(block.end) 下课")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            } else if current == nil, currentBreak == nil, let block = nextBlock {
                HStack {
                    Text("\(block.start) 上课")
                    Spacer()
                    Text("\(block.end) 下课")
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(panelColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(panelStroke, lineWidth: 1)
        }
        .shadow(color: panelShadow, radius: 6, y: 2)
    }

    private func todayBlock(for entry: ClassEntry) -> TodayBlock? {
        model.todayBlocks.first { $0.id == entry.blockStart }
    }

    private func formatDuration(_ minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours > 0 && rest > 0 { return "\(hours) 小时 \(rest) 分钟" }
        if hours > 0 { return "\(hours) 小时" }
        return "\(rest) 分钟"
    }

    // MARK: - 网格

    private static let timeColumnWidth: CGFloat = 88
    private static let minimumDayWidth: CGFloat = 96
    private static let headerHeight: CGFloat = 64

    /// 默认时间表的 class 区间，作为原子时间轴的基准行。
    private var baseIntervals: [(start: Int, end: Int)] {
        defaultClassEntries.compactMap { entry -> (start: Int, end: Int)? in
            guard let start = minutesOfDay(entry.start),
                  let end = minutesOfDay(entry.end),
                  start < end
            else { return nil }
            return (start: start, end: end)
        }
    }

    /// 当前显示周 7 天实际使用时间表的 class 区间。
    private func otherIntervals(for week: Int) -> [(start: Int, end: Int)] {
        var intervals: [(start: Int, end: Int)] = []
        for dayKey in Self.dayKeys {
            guard let layout = model.dayLayout(for: dayKey, week: week) else { continue }
            for entry in layout.entries where entry.type == .`class` {
                guard let start = minutesOfDay(entry.start),
                      let end = minutesOfDay(entry.end),
                      start < end
                else { continue }
                intervals.append((start: start, end: end))
            }
        }
        return intervals
    }

    private func makeTimeline(for week: Int) -> GridTimeline {
        GridTimeline(base: baseIntervals, others: otherIntervals(for: week))
    }

    /// 默认时间表的 class 时间点，作为左侧时间列与时间提示的参考。
    private var defaultClassEntries: [Schedule.TimeEntry] {
        guard let schedule = model.schedule,
              let layout = schedule.timeLayouts[schedule.meta.defaultTimeLayout]
        else { return [] }
        return layout.entries.filter { $0.type == .`class` }
    }

    private func placement(
        for entry: Schedule.TimeEntry,
        in timeline: GridTimeline
    ) -> GridTimeline.Placement? {
        guard let start = minutesOfDay(entry.start),
              let end = minutesOfDay(entry.end)
        else { return nil }
        return timeline.placement(start: start, end: end)
    }

    /// 一个连堂块在时间轴上的完整背景范围（从第一节开始到最后一节结束）。
    private struct BlockRender: Identifiable {
        let id: String
        let tint: Color
        let isCurrent: Bool
        let top: CGFloat
        let height: CGFloat
    }

    private func currentSlots(dayKey: String, week: Int) -> Set<String> {
        guard dayKey == todayKey,
              model.now?.week == week,
              let current = model.now?.current else { return [] }
        return Set(model.blockSlots(for: current, dayKey: todayKey, week: week))
    }

    /// 网格底层：星期列之间的发丝竖线，以及原子时间段的横向行线。
    private func gridGuides(segments: [GridTimeline.Segment],
                            contentWidth: CGFloat,
                            bodyHeight: CGFloat,
                            dayWidth: CGFloat) -> some View {
        Canvas { context, size in
            var guides = Path()
            for index in 1..<Self.dayKeys.count {
                let x = Self.timeColumnWidth + CGFloat(index) * dayWidth
                guides.move(to: CGPoint(x: x, y: 0))
                guides.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(guides, with: .color(hairlineColor), lineWidth: 1)

            var rows = Path()
            for (index, segment) in segments.enumerated() where index > 0 {
                rows.move(to: CGPoint(x: Self.timeColumnWidth, y: segment.top))
                rows.addLine(to: CGPoint(x: size.width, y: segment.top))
            }
            context.stroke(rows, with: .color(hairlineColor), lineWidth: 1)
        }
        .frame(width: contentWidth, height: bodyHeight)
        .allowsHitTesting(false)
    }

    /// 三页轮播：左页是上一周、中间是当前周、右页是下一周。
    /// 页面在同一竖直 ScrollView 里横向排列，横向位移由 WeekPager 驱动。
    private var weekPagerView: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let current = model.displayWeek
            let previous = current > 1 ? current - 1 : nil
            let next = current < model.maxWeek ? current + 1 : nil

            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    weekPage(week: previous, width: width, placeholder: "已是第一周")
                    weekPage(week: current, width: width, placeholder: nil)
                    weekPage(week: next, width: width, placeholder: "已是最后一周")
                }
                .frame(width: width * 3, alignment: .leading)
                .offset(x: -width + pager.offset)
            }
            .onAppear { pager.updatePageWidth(width) }
            .onChange(of: width) { _, newWidth in
                pager.updatePageWidth(newWidth)
            }
        }
        .background(panelColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(panelStroke, lineWidth: 1)
        }
        .shadow(color: panelShadow, radius: 8, y: 2)
    }

    private func weekPage(week: Int?, width: CGFloat, placeholder: String?) -> some View {
        Group {
            if let week {
                weekContent(week: week, width: width)
            } else {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                        .font(.title2)
                        .foregroundStyle(.quaternary)
                    Text(placeholder ?? "")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                .frame(width: width, height: 320)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    private func weekContent(week: Int, width: CGFloat) -> some View {
        let availableWidth = max(0, width - Self.timeColumnWidth)
        let dayWidth = max(Self.minimumDayWidth,
                           (availableWidth / CGFloat(Self.dayKeys.count)).rounded(.down))
        let contentWidth = Self.timeColumnWidth + dayWidth * CGFloat(Self.dayKeys.count)
        let timeline = makeTimeline(for: week)
        let bodyHeight = max(1, timeline.totalHeight)

        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                cornerCell
                    .frame(width: Self.timeColumnWidth)
                ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { _, key in
                    weekdayHeaderCell(key: key, label: weekdayLabel(for: key), week: week)
                        .frame(width: dayWidth)
                }
            }
            .frame(height: Self.headerHeight)

            ZStack(alignment: .topLeading) {
                gridGuides(segments: timeline.segments, contentWidth: contentWidth,
                           bodyHeight: bodyHeight, dayWidth: dayWidth)
                HStack(alignment: .top, spacing: 0) {
                    timeColumn(timeline: timeline, week: week)
                        .frame(width: Self.timeColumnWidth, height: bodyHeight,
                               alignment: .topLeading)
                    ForEach(Self.dayKeys, id: \.self) { dayKey in
                        dayColumn(dayKey: dayKey, week: week, timeline: timeline)
                            .frame(width: dayWidth, height: bodyHeight,
                                   alignment: .topLeading)
                    }
                }
            }
            .frame(width: contentWidth, height: bodyHeight, alignment: .topLeading)
        }
        .frame(width: contentWidth, alignment: .topLeading)
    }

    private var cornerCell: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.headerHeight)
            .overlay(alignment: .bottom) { horizontalDivider }
    }

    private func weekdayHeaderCell(key: String, label: String, week: Int) -> some View {
        // 只有显示的是当前周时，才把实际今天标出来。
        let isCurrentWeek = week == model.now?.week
        let isToday = isCurrentWeek && key == todayKey
        let layoutId = model.layoutId(for: key, week: week)
        let layoutName = model.schedule?.timeLayouts[layoutId]?.name
        let isDefaultLayout = layoutId == model.schedule?.meta.defaultTimeLayout

        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.callout.bold())
                if isToday {
                    Text("今天")
                        .font(.caption2.bold())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.tint.opacity(0.18), in: Capsule())
                }
            }
            Text(dateLabel(for: key, week: week))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
            if let layoutName {
                if isDefaultLayout {
                    Text(layoutName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(layoutName)
                        .font(.caption2.bold())
                        .foregroundStyle(.tint)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.tint.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.headerHeight)
        .background(isToday ? todayTint : Color.clear)
        .overlay(alignment: .leading) { verticalDivider }
        .overlay(alignment: .bottom) { horizontalDivider }
        .contentShape(Rectangle())
        .onTapGesture { openDayLayoutEditor(dayKey: key, week: week) }
        .help("点击编辑\(label)使用的时间表")
    }

    /// 打开该星期的时间表规则编辑 sheet；页面所在周作为规则预览周。
    private func openDayLayoutEditor(dayKey: String, week: Int) {
        guard model.schedule != nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        editingDayLayout = DayLayoutEditContext(dayKey: dayKey, week: week)
    }

    /// 指定周中该星期对应的日期，格式 M/d。
    private func dateLabel(for dayKey: String, week: Int) -> String {
        guard let rawStart = model.schedule?.meta.semesterStart,
              let start = Self.semesterStartDate(from: rawStart),
              let index = Self.dayKeys.firstIndex(of: dayKey)
        else { return "" }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // 第 1 周是包含 semesterStart 的那一周，周一是日期列的起点。
        let weekday = calendar.component(.weekday, from: start)
        let offsetToMonday = (weekday + 5) % 7
        guard let weekOneMonday = calendar.date(byAdding: .day, value: -offsetToMonday,
                                                to: start) else {
            return ""
        }
        let offset = (week - 1) * 7 + index
        guard let date = calendar.date(byAdding: .day, value: offset, to: weekOneMonday) else {
            return ""
        }
        return Self.headerDateFormatter.string(from: date)
    }

    private static let headerDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d"
        return formatter
    }()

    private static func semesterStartDate(from value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private func timeColumn(timeline: GridTimeline, week: Int) -> some View {
        // 左栏显示“今天这个星期几”在显示周实际生效的作息；
        // 今天的节次跨原子行时合并成一块，不在今天作息里的行留空。
        let todayEntries = model.dayLayout(for: todayKey, week: week)?
            .entries.filter { $0.type == .`class` } ?? []
        return ZStack(alignment: .topLeading) {
            ForEach(todayEntries, id: \.id) { entry in
                if let placement = placement(for: entry, in: timeline) {
                    periodTimeLabel(entry)
                        .frame(width: Self.timeColumnWidth, alignment: .topTrailing)
                        .offset(y: placement.top)
                }
            }
        }
        .frame(width: Self.timeColumnWidth, height: timeline.totalHeight, alignment: .topLeading)
        .overlay(alignment: .trailing) {
            Rectangle().fill(hairlineColor).frame(width: 1)
        }
    }

    private func periodTimeLabel(_ entry: Schedule.TimeEntry) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(entry.name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text("\(entry.start)–\(entry.end)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.trailing, 7)
        .padding(.top, 5)
    }

    private func dayColumn(dayKey: String, week: Int, timeline: GridTimeline) -> some View {
        let entries = model.dayLayout(for: dayKey, week: week)?
            .entries.filter { $0.type == .`class` } ?? []
        let activeSlots = currentSlots(dayKey: dayKey, week: week)
        let blocks: [BlockRender] = entries.compactMap { entry in
            guard let resolved = model.entry(dayKey: dayKey, slotId: entry.id, week: week),
                  resolved.blockStart == entry.id,
                  let first = placement(for: entry, in: timeline),
                  let lastSlot = model.blockSlots(for: resolved, dayKey: dayKey, week: week).last,
                  let lastEntry = entries.first(where: { $0.id == lastSlot }),
                  let last = placement(for: lastEntry, in: timeline)
            else { return nil }
            let bottom = last.top + last.height
            return BlockRender(
                id: resolved.blockStart,
                tint: color(for: resolved),
                isCurrent: activeSlots.contains(resolved.blockStart),
                top: first.top,
                height: max(1, bottom - first.top)
            )
        }
        let hintSlots = timeHintSlots(entries: entries, dayKey: dayKey, week: week)
        return ZStack(alignment: .topLeading) {
            ForEach(blocks) { block in
                blockBackground(block, dayKey: dayKey)
            }
            ForEach(entries, id: \.id) { entry in
                if let placement = placement(for: entry, in: timeline) {
                    let key = "\(dayKey)-\(entry.id)"
                    classCell(dayKey: dayKey, entry: entry, week: week,
                              activeSlots: activeSlots,
                              timeHint: hintSlots[entry.id],
                              isHovered: hoveredCell == key,
                              onHover: { hovering in
                                  if hovering {
                                      hoveredCell = key
                                  } else if hoveredCell == key {
                                      hoveredCell = nil
                                  }
                              })
                        .frame(height: max(1, placement.height))
                        .offset(y: placement.top)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 连堂块无论中间隔多久都画成一块：从第一节顶部一直覆盖到最后一节底部。
    private func blockBackground(_ block: BlockRender, dayKey: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let fill = block.isCurrent
            ? block.tint
            : blended(block.tint, over: panelColor, alpha: colorScheme == .dark ? 0.24 : 0.16)
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(fill)
            if !block.isCurrent {
                Rectangle()
                    .fill(block.tint)
                    .frame(width: 4)
            }
        }
        .clipShape(shape)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: block.height)
        .offset(y: block.top)
        .contentShape(Rectangle())
        .onTapGesture {
            NSApp.activate(ignoringOtherApps: true)
            editingCell = CellEditContext(dayKey: dayKey, slotId: block.id)
        }
    }

    /// 合并后的连堂块只在最后一段标一次整块的起止时间；时间与默认时间表相同则不标。
    private func timeHintSlots(entries: [Schedule.TimeEntry],
                               dayKey: String,
                               week: Int) -> [String: String] {
        var hints: [String: String] = [:]
        for entry in entries {
            guard let resolved = model.entry(dayKey: dayKey, slotId: entry.id, week: week),
                  resolved.blockStart == entry.id
            else { continue }
            let slots = model.blockSlots(for: resolved, dayKey: dayKey, week: week)
            let blockEntries = slots.compactMap { id in entries.first { $0.id == id } }
            guard let first = blockEntries.first, let last = blockEntries.last else { continue }
            let differs = blockEntries.contains { item in
                guard let def = defaultClassEntries.first(where: { $0.id == item.id }) else {
                    return true
                }
                return def.start != item.start || def.end != item.end
            }
            if differs {
                hints[last.id] = "\(first.start)–\(last.end)"
            }
        }
        return hints
    }

    private func classCell(dayKey: String,
                           entry: Schedule.TimeEntry,
                           week: Int,
                           activeSlots: Set<String>,
                           timeHint: String?,
                           isHovered: Bool,
                           onHover: @escaping (Bool) -> Void) -> some View {
        let resolved = model.entry(dayKey: dayKey, slotId: entry.id, week: week)
        let blockSlots = resolved.map { model.blockSlots(for: $0, dayKey: dayKey, week: week) } ?? []
        let isBlockStart = blockSlots.first == entry.id
        let tint = resolved.map { color(for: $0) } ?? .gray
        // 连堂块内任意一节都编辑块起点；空单元格编辑自身。
        let editSlotId = resolved?.blockStart ?? entry.id

        // 只有块起点显示科目内容；块内后续节只保留背景。
        let showsContent = resolved != nil && isBlockStart

        let isCurrent = activeSlots.contains(entry.id)
        // 当前课：整块填充科目色（与左侧竖条一致），用对比色文字；其余课程保持浅底 + 竖条。
        let foreground = isCurrent ? contrastingTextColor(for: tint) : Color.primary
        let secondary = isCurrent ? foreground.opacity(0.78) : Color.secondary

        return ZStack(alignment: .topLeading) {
            if let resolved {
                if showsContent {
                    subjectContent(
                        resolved,
                        periodTitle: model.blockTitle(for: resolved, dayKey: dayKey, week: week),
                        foreground: foreground,
                        secondary: secondary
                    )
                    .padding(.leading, 11)
                    .padding(7)
                }
            } else if isHovered {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(hoverFill)
                    .padding(3)
            }

            if let timeHint {
                Text(timeHint)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(resolved == nil ? Color.secondary : secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: .bottomTrailing)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .onTapGesture {
            // SwiftPM 直接启动时窗口可能不是 key window，先激活再开 sheet。
            NSApp.activate(ignoringOtherApps: true)
            editingCell = CellEditContext(dayKey: dayKey, slotId: editSlotId)
        }
    }

    /// 根据背景亮度选择黑或白文字。
    private func contrastingTextColor(for background: Color) -> Color {
        guard let srgb = NSColor(background).usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.2126 * srgb.redComponent
            + 0.7152 * srgb.greenComponent
            + 0.0722 * srgb.blueComponent
        return luminance > 0.6 ? .black : .white
    }

    /// 把半透明强调色预混到卡片底色上，得到不透明色，避免网格导线透出来。
    private func blended(_ foreground: Color, over background: Color, alpha: CGFloat) -> Color {
        guard let fg = NSColor(foreground).usingColorSpace(.sRGB),
              let bg = NSColor(background).usingColorSpace(.sRGB)
        else { return foreground }
        let a = min(max(alpha, 0), 1)
        return Color(
            red: fg.redComponent * a + bg.redComponent * (1 - a),
            green: fg.greenComponent * a + bg.greenComponent * (1 - a),
            blue: fg.blueComponent * a + bg.blueComponent * (1 - a),
            opacity: 1
        )
    }

    private func subjectContent(_ entry: ClassEntry,
                                periodTitle: String,
                                foreground: Color,
                                secondary: Color) -> some View {
        let subject = model.subject(for: entry)
        return VStack(alignment: .leading, spacing: 3) {
            Text(periodTitle)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(secondary)
                .lineLimit(1)
            Text(subject?.name ?? entry.subject)
                .font(.callout.bold())
                .foregroundStyle(foreground)
                .lineLimit(2)
            if let location = entry.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption2)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            if let teacher = subject?.teacher, !teacher.isEmpty {
                Text(teacher)
                    .font(.caption2)
                    .foregroundStyle(secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 当前课高亮整个连堂块：上下边只画在块的首尾，左右边每行连续。
    private var horizontalDivider: some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(height: 1)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(hairlineColor)
            .frame(width: 1)
    }

    // MARK: - 展示辅助

    private func entryDescription(_ entry: ClassEntry, includeTime: Bool) -> String {
        let name = model.subject(for: entry)?.name ?? entry.subject
        var parts: [String] = []
        if includeTime, let timeEntry = model.timeEntry(for: entry) {
            parts.append("\(timeEntry.start)–\(timeEntry.end)")
        }
        parts.append(name)
        if let location = entry.location, !location.isEmpty {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }

    private func color(for entry: ClassEntry) -> Color {
        Color(hex: model.subject(for: entry)?.color ?? "#8E8E93")
    }
}

// MARK: - 共享辅助

/// 星期 key 的中文名，与 docs/format.md 的 grid key 对应。
func weekdayLabel(for dayKey: String) -> String {
    switch dayKey {
    case "mon": return "周一"
    case "tue": return "周二"
    case "wed": return "周三"
    case "thu": return "周四"
    case "fri": return "周五"
    case "sat": return "周六"
    case "sun": return "周日"
    default: return dayKey
    }
}

extension String {
    /// 去掉首尾空白；结果为空时返回 nil，用于可省略字段。
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Color {
    /// 解析 "#RRGGBB"；非法值回退为灰色。
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = UInt32(value, radix: 16) else {
            self = .gray
            return
        }
        self.init(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }

    /// 转为 "#RRGGBB"；无法转换到 sRGB 时回退为灰色。
    var hexString: String {
        guard let rgb = NSColor(self).usingColorSpace(.sRGB) else { return "#8E8E93" }
        let red = Int((rgb.redComponent * 255).rounded())
        let green = Int((rgb.greenComponent * 255).rounded())
        let blue = Int((rgb.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}
