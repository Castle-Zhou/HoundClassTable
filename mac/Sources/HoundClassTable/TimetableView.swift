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

    private static let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    private var todayKey: String {
        ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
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
        .frame(minWidth: 900, minHeight: 560)
        .navigationTitle(model.schedule?.meta.name ?? "HoundClassTable")
        .sheet(item: $editingCell) { context in
            CellEditorView(model: model, dayKey: context.dayKey, slotId: context.slotId) { slotId in
                editingCell = CellEditContext(dayKey: context.dayKey, slotId: slotId)
            }
        }
        .sheet(item: $editingDayLayout) { context in
            DayLayoutEditorView(model: model, dayKey: context.dayKey, week: context.week)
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
        HStack(spacing: 8) {
            if let current = model.now?.current {
                Circle()
                    .fill(color(for: current).gradient)
                    .frame(width: 8, height: 8)
                Text("正在上")
                    .font(.callout.bold())
                Text(entryDescription(current, includeTime: true))
                    .font(.callout)
            } else if let currentBreak = model.now?.currentBreak {
                Image(systemName: "cup.and.saucer")
                    .foregroundStyle(.secondary)
                Text(currentBreak.displayTitle)
                    .font(.callout.bold())
                Text("\(currentBreak.name) · \(currentBreak.start)–\(currentBreak.end)")
                    .font(.callout)
            } else if let next = model.now?.next {
                Image(systemName: "arrow.right.circle")
                    .foregroundStyle(.secondary)
                Text("下一节")
                    .font(.callout.bold())
                Text(entryDescription(next, includeTime: true))
                    .font(.callout)
            } else {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Text("今天没有课了")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 网格

    private static let timeColumnWidth: CGFloat = 76
    private static let minimumDayWidth: CGFloat = 96
    private static let headerHeight: CGFloat = 64
    private static let rowHeight: CGFloat = 76

    /// 网格中的一行：当前显示周所有实际使用时间表的 class 时间点并集。
    private struct GridRow: Identifiable {
        let id: String
        let name: String
        /// 行头显示的默认时间：优先 defaultTimeLayout，否则首个包含该 id 的时间表。
        let start: String
        let end: String
    }

    /// 行集合 = 7 天实际使用的时间表中 class 时间点 id 的并集。
    /// 先按默认时间表的 class 顺序，未出现过的 id 再按天/时间顺序追加。
    private func gridRows(for week: Int) -> [GridRow] {
        guard let schedule = model.schedule else { return [] }
        var rows: [GridRow] = []
        var seen = Set<String>()

        let defaultEntries = schedule.timeLayouts[schedule.meta.defaultTimeLayout]?.entries ?? []
        for entry in defaultEntries where entry.type == .`class` {
            guard seen.insert(entry.id).inserted else { continue }
            rows.append(GridRow(id: entry.id, name: entry.name, start: entry.start, end: entry.end))
        }

        for dayKey in Self.dayKeys {
            guard let layout = model.dayLayout(for: dayKey, week: week) else { continue }
            for entry in layout.entries where entry.type == .`class` {
                guard seen.insert(entry.id).inserted else { continue }
                rows.append(GridRow(id: entry.id, name: entry.name,
                                    start: entry.start, end: entry.end))
            }
        }

        return rows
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
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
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
        let rows = gridRows(for: week)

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

            HStack(alignment: .top, spacing: 0) {
                timeColumn(rows: rows)
                    .frame(width: Self.timeColumnWidth)
                ForEach(Self.dayKeys, id: \.self) { dayKey in
                    dayColumn(dayKey: dayKey, rows: rows, week: week)
                        .frame(width: dayWidth)
                }
            }
        }
        .frame(width: contentWidth, alignment: .topLeading)
    }

    private var cornerCell: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.headerHeight)
            .background(.quaternary.opacity(0.4))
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
        .background(.quaternary.opacity(isToday ? 0.9 : 0.4))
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

    private func timeColumn(rows: [GridRow]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                timeCell(row)
            }
        }
    }

    private func timeCell(_ row: GridRow) -> some View {
        VStack(spacing: 2) {
            Text(row.name)
                .font(.caption.bold())
            Text("\(row.start)–\(row.end)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight)
        .background(.quaternary.opacity(0.4))
        .overlay(alignment: .bottom) { horizontalDivider }
    }

    private func dayColumn(dayKey: String, rows: [GridRow], week: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                classCell(dayKey: dayKey, row: row, week: week)
            }
        }
    }

    private func classCell(dayKey: String, row: GridRow, week: Int) -> some View {
        let slotEntry = model.timeEntry(slotId: row.id, dayKey: dayKey, week: week)
        let availableEntry = slotEntry?.type == .`class` ? slotEntry : nil
        let resolved = availableEntry == nil
            ? nil
            : model.entry(dayKey: dayKey, slotId: row.id, week: week)
        let blockSlots = resolved.map { model.blockSlots(for: $0, dayKey: dayKey, week: week) } ?? []
        let isBlockStart = blockSlots.first == row.id
        let isBlockEnd = blockSlots.last == row.id
        let tint = resolved.map { color(for: $0) } ?? .gray
        // 连堂块内任意一节都编辑块起点；空单元格编辑自身。
        let editSlotId = resolved?.blockStart ?? row.id

        // 当天这节的作息与行头的默认时间不同时，标出当天自己的时间。
        let dayTimeLabel = availableEntry.map { "\($0.start)–\($0.end)" }
        let showsTimeHint = availableEntry.map { $0.start != row.start || $0.end != row.end } ?? false

        // 只有块起点显示科目内容；块内后续行只保留连续背景
        let showsContent = resolved != nil && isBlockStart

        let topRadius: CGFloat = isBlockStart ? 8 : 0
        let bottomRadius: CGFloat = isBlockEnd ? 8 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: topRadius,
                                           bottomLeadingRadius: bottomRadius,
                                           bottomTrailingRadius: bottomRadius,
                                           topTrailingRadius: topRadius)

        let currentSlots: [String] = {
            guard dayKey == todayKey,
                  model.now?.week == week,
                  let current = model.now?.current else { return [] }
            return model.blockSlots(for: current, dayKey: todayKey, week: week)
        }()
        let isCurrent = currentSlots.contains(row.id)
        // 当前课：整块填充科目色（与左侧竖条一致），用对比色文字；其余课程保持浅底 + 竖条。
        let foreground = isCurrent ? contrastingTextColor(for: tint) : Color.primary
        let secondary = isCurrent ? foreground.opacity(0.78) : Color.secondary

        return ZStack(alignment: .topLeading) {
            if let resolved {
                // 背景与左侧色条作为整体裁剪，四条圆角由同一个形状决定。
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(isCurrent ? tint : tint.opacity(colorScheme == .dark ? 0.24 : 0.16))
                    if !isCurrent {
                        Rectangle()
                            .fill(tint)
                            .frame(width: 4)
                    }
                }
                .clipShape(shape)
                if showsContent {
                    subjectContent(resolved, foreground: foreground, secondary: secondary)
                        .padding(.leading, 11)
                        .padding(7)
                }
            } else {
                Rectangle()
                    .fill(.background.opacity(0.35))
            }

            if showsTimeHint, let dayTimeLabel {
                Text(dayTimeLabel)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(resolved == nil ? Color.secondary : secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: .bottomTrailing)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight)
        .overlay(alignment: .bottom) {
            if resolved == nil || isBlockEnd {
                horizontalDivider
            }
        }
        .overlay(alignment: .leading) {
            if resolved == nil {
                verticalDivider
            }
        }
        .contentShape(Rectangle())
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

    private func subjectContent(_ entry: ClassEntry,
                                foreground: Color,
                                secondary: Color) -> some View {
        let subject = model.subject(for: entry)
        return VStack(alignment: .leading, spacing: 3) {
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
            .fill(.quaternary.opacity(0.7))
            .frame(height: 1)
    }

    private var verticalDivider: some View {
        Rectangle()
            .fill(.quaternary.opacity(0.7))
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
