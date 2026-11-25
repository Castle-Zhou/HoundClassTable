import HoundCore
import SwiftUI

/// 课表网格：星期 × 节次，当前课高亮，支持切换查看周次。
struct TimetableView: View {
    @ObservedObject var model: AppModel

    private static let dayKeys = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    private static let dayLabels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    private var todayKey: String {
        ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = model.loadError {
                errorBanner(error)
            }
            nowBanner
            grid
        }
        .padding(16)
        .frame(minWidth: 900, minHeight: 560)
        .navigationTitle(model.schedule?.meta.name ?? "HoundClassTable")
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

            if !model.followsCurrentWeek {
                Button("回到本周") { model.backToCurrentWeek() }
                    .buttonStyle(.bordered)
            }

            HStack(spacing: 4) {
                Button {
                    model.goToPreviousWeek()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(model.displayWeek <= 1)

                Text("第 \(model.displayWeek) 周")
                    .font(.headline.monospacedDigit())
                    .frame(minWidth: 76)

                Button {
                    model.goToNextWeek()
                } label: {
                    Image(systemName: "chevron.right")
                }
                .disabled(model.displayWeek >= model.maxWeek)
            }
            .buttonStyle(.bordered)
        }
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
    private static let headerHeight: CGFloat = 34
    private static let rowHeight: CGFloat = 76

    /// 当前时间表中参与 grid 的节次（break 不显示为行）。
    private var classEntries: [Schedule.TimeEntry] {
        model.timeLayout?.entries.filter { $0.type == .`class` } ?? []
    }

    private var grid: some View {
        GeometryReader { geometry in
            let availableWidth = max(0, geometry.size.width - Self.timeColumnWidth)
            let dayWidth = max(Self.minimumDayWidth,
                               availableWidth / CGFloat(Self.dayKeys.count))
            let contentWidth = Self.timeColumnWidth + dayWidth * CGFloat(Self.dayKeys.count)

            ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        cornerCell
                            .frame(width: Self.timeColumnWidth)
                        ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { index, key in
                            weekdayHeaderCell(key: key, label: Self.dayLabels[index])
                                .frame(width: dayWidth)
                        }
                    }
                    .frame(height: Self.headerHeight)

                    HStack(alignment: .top, spacing: 0) {
                        timeColumn
                            .frame(width: Self.timeColumnWidth)
                        ForEach(Self.dayKeys, id: \.self) { dayKey in
                            dayColumn(dayKey: dayKey)
                                .frame(width: dayWidth)
                        }
                    }
                }
                .frame(width: contentWidth, alignment: .leading)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var cornerCell: some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: Self.headerHeight)
            .background(.quaternary.opacity(0.4))
            .overlay(alignment: .bottom) { horizontalDivider }
    }

    private func weekdayHeaderCell(key: String, label: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.callout.bold())
            if key == todayKey {
                Text("今天")
                    .font(.caption2.bold())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.tint.opacity(0.18), in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.headerHeight)
        .background(.quaternary.opacity(key == todayKey ? 0.9 : 0.4))
        .overlay(alignment: .leading) { verticalDivider }
        .overlay(alignment: .bottom) { horizontalDivider }
    }

    private var timeColumn: some View {
        VStack(spacing: 0) {
            ForEach(classEntries, id: \.id) { entry in
                timeCell(entry)
            }
        }
    }

    private func timeCell(_ entry: Schedule.TimeEntry) -> some View {
        VStack(spacing: 2) {
            Text(entry.name)
                .font(.caption.bold())
            Text("\(entry.start)–\(entry.end)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight)
        .background(.quaternary.opacity(0.4))
        .overlay(alignment: .bottom) { horizontalDivider }
    }

    private func dayColumn(dayKey: String) -> some View {
        VStack(spacing: 0) {
            ForEach(classEntries, id: \.id) { entry in
                classCell(dayKey: dayKey, slotId: entry.id)
            }
        }
    }

    private func classCell(dayKey: String, slotId: String) -> some View {
        let resolved = model.entry(dayKey: dayKey, slotId: slotId, week: model.displayWeek)
        let blockSlots = resolved.map { model.blockSlots(for: $0) } ?? []
        let isBlockStart = blockSlots.first == slotId
        let isBlockEnd = blockSlots.last == slotId
        let tint = resolved.map { color(for: $0) } ?? .gray

        // 只有块起点显示科目内容；块内后续行只保留连续背景
        let showsContent = resolved != nil && isBlockStart

        let topRadius: CGFloat = isBlockStart ? 8 : 0
        let bottomRadius: CGFloat = isBlockEnd ? 8 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: topRadius,
                                           bottomLeadingRadius: bottomRadius,
                                           bottomTrailingRadius: bottomRadius,
                                           topTrailingRadius: topRadius)

        let currentSlots: [String] = {
            guard model.followsCurrentWeek, dayKey == todayKey,
                  model.now?.week == model.displayWeek,
                  let current = model.now?.current else { return [] }
            return model.blockSlots(for: current)
        }()
        let isCurrent = currentSlots.contains(slotId)

        return ZStack(alignment: .topLeading) {
            if let resolved {
                Rectangle()
                    .fill(tint.opacity(0.16))
                Rectangle()
                    .fill(tint)
                    .frame(width: 4)
                    .frame(maxHeight: .infinity)
                if showsContent {
                    subjectContent(resolved)
                        .padding(.leading, 11)
                        .padding(7)
                }
            } else {
                Rectangle()
                    .fill(.background.opacity(0.35))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.rowHeight)
        .overlay(alignment: .bottom) {
            if resolved == nil || isBlockEnd {
                horizontalDivider
            }
        }
        .overlay(alignment: .leading) { verticalDivider }
        .overlay {
            if isCurrent {
                currentHighlight(tint: tint, isStart: isBlockStart, isEnd: isBlockEnd)
            }
        }
        .clipShape(shape)
    }

    private func subjectContent(_ entry: ClassEntry) -> some View {
        let subject = model.subject(for: entry)
        return VStack(alignment: .leading, spacing: 3) {
            Text(subject?.name ?? entry.subject)
                .font(.callout.bold())
                .lineLimit(2)
            if let location = entry.location, !location.isEmpty {
                Label(location, systemImage: "mappin.and.ellipse")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let teacher = subject?.teacher, !teacher.isEmpty {
                Text(teacher)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 当前课高亮整个连堂块：上下边只画在块的首尾，左右边每行连续。
    private func currentHighlight(tint: Color, isStart: Bool, isEnd: Bool) -> some View {
        ZStack {
            Rectangle()
                .fill(tint)
                .frame(width: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(tint)
                .frame(width: 2)
                .frame(maxWidth: .infinity, alignment: .trailing)
            if isStart {
                Rectangle()
                    .fill(tint)
                    .frame(height: 2)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            if isEnd {
                Rectangle()
                    .fill(tint)
                    .frame(height: 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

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
}
