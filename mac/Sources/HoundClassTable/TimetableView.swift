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

    /// 当前时间表中参与 grid 的节次（break 不显示为行）。
    private var classEntries: [Schedule.TimeEntry] {
        model.timeLayout?.entries.filter { $0.type == .`class` } ?? []
    }

    private var grid: some View {
        GeometryReader { geometry in
            ScrollView([.horizontal, .vertical]) {
                LazyVGrid(columns: columns, spacing: 1) {
                    weekdayHeader
                    ForEach(classEntries, id: \.id) { timeEntry in
                        timeCell(timeEntry)
                        ForEach(Self.dayKeys, id: \.self) { dayKey in
                            classCell(dayKey: dayKey, slotId: timeEntry.id)
                        }
                    }
                }
                .frame(minWidth: max(0, geometry.size.width - 1))
                .padding(1)
            }
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var columns: [GridItem] {
        [GridItem(.fixed(76), spacing: 1)]
            + Self.dayKeys.map { _ in GridItem(.flexible(minimum: 96), spacing: 1) }
    }

    private var weekdayHeader: some View {
        Group {
            Text("")
            ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { index, key in
                HStack(spacing: 4) {
                    Text(Self.dayLabels[index])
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
                .frame(height: 34)
                .background(.quaternary.opacity(key == todayKey ? 0.9 : 0.4))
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
        .frame(height: 76)
        .background(.quaternary.opacity(0.4))
    }

    @ViewBuilder
    private func classCell(dayKey: String, slotId: String) -> some View {
        let entry = model.entry(dayKey: dayKey, slotId: slotId, week: model.displayWeek)
        let isCurrent = model.followsCurrentWeek
            && dayKey == todayKey
            && model.now?.current?.slot == slotId
            && model.now?.week == model.displayWeek

        if let entry {
            let subject = model.subject(for: entry)
            let tint = color(for: entry)
            VStack(alignment: .leading, spacing: 3) {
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
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 76)
            .background(tint.opacity(0.16))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(tint)
                    .frame(width: 4)
            }
            .overlay {
                if isCurrent {
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(tint, lineWidth: 2)
                }
            }
        } else {
            Color.clear
                .frame(height: 76)
                .background(.background.opacity(0.35))
        }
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
