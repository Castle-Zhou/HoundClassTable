import HoundCore
import SwiftUI

/// 原生菜单顶部的自定义状态区：当前课/下一节、连堂分段进度与今日结束。
/// 其余课程列表和操作由原生 NSMenuItem 提供。
struct MenuStatusView: View {
    @ObservedObject var model: AppModel
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            switch model.barPhase {
            case .current(let block):
                currentView(block)
            case .next(let block, let minutesUntil):
                nextView(block, minutesUntil: minutesUntil)
            case .finished:
                finishedView
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(width: width, alignment: .topLeading)
        .background(Color.clear)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("第 \(model.now?.week ?? model.displayWeek) 周 · \(weekdayLabel)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(Self.clockFormatter.string(from: Date()))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func currentView(_ block: TodayBlock) -> some View {
        let now = AppModel.currentMinuteOfDay()
        let tint = Color(hex: block.subject?.color ?? "#8E8E93")
        let inGap = !block.segments.contains {
            $0.startMinutes <= now && now < $0.endMinutes
        }
        let remaining = max(0, block.endMinutes - now)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                Text(inGap ? "课间休息" : "正在上")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(block.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("还剩 \(remaining) 分钟")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(block.subject?.name ?? block.entry.subject)
                .font(.title3.bold())
                .lineLimit(1)

            progressBar(block, now: now, tint: tint)

            HStack {
                Text(block.start)
                Spacer()
                Text(block.end)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)

            HStack(spacing: 6) {
                if let location = block.entry.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.and.ellipse")
                }
                if let teacher = block.subject?.teacher, !teacher.isEmpty {
                    Text(teacher)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func progressBar(_ block: TodayBlock, now: Int, tint: Color) -> some View {
        let segments = block.segments.isEmpty
            ? [TodayBlockSegment(id: block.id,
                                 startMinutes: block.startMinutes,
                                 endMinutes: block.endMinutes)]
            : block.segments
        let total = max(1, block.endMinutes - block.startMinutes)

        return GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(segments) { segment in
                    let fraction = CGFloat(segment.endMinutes - segment.startMinutes)
                        / CGFloat(total)
                    let width = max(4, geometry.size.width * fraction - 3)
                    let fill = progress(for: segment, now: now)

                    Capsule()
                        .fill(tint.opacity(0.18))
                        .frame(width: width)
                        .overlay(alignment: .leading) {
                            GeometryReader { inner in
                                Capsule()
                                    .fill(tint)
                                    .frame(width: inner.size.width * fill)
                            }
                        }
                }
            }
            .frame(width: geometry.size.width, alignment: .leading)
        }
        .frame(height: 8)
    }

    private func progress(for segment: TodayBlockSegment, now: Int) -> CGFloat {
        if now >= segment.endMinutes { return 1 }
        if now <= segment.startMinutes { return 0 }
        let duration = max(1, segment.endMinutes - segment.startMinutes)
        return CGFloat(now - segment.startMinutes) / CGFloat(duration)
    }

    private func nextView(_ block: TodayBlock, minutesUntil: Int) -> some View {
        let tint = Color(hex: block.subject?.color ?? "#8E8E93")

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 7, height: 7)
                Text("下一节")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(block.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(countdown(minutesUntil))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Text(block.subject?.name ?? block.entry.subject)
                .font(.title3.bold())
                .lineLimit(1)

            Text("\(block.start)–\(block.end)")
                .font(.callout.monospacedDigit())

            HStack(spacing: 6) {
                if let location = block.entry.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.and.ellipse")
                }
                if let teacher = block.subject?.teacher, !teacher.isEmpty {
                    Text(teacher)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    private func countdown(_ minutes: Int) -> String {
        guard minutes > 0 else { return "即将开始" }
        if minutes < 60 { return "\(minutes) 分钟后" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) 小时后" : "\(hours) 小时 \(rest) 分钟后"
    }

    private var finishedView: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                Text(model.todayBlocks.isEmpty ? "今天没有课" : "今日课程结束")
                    .font(.headline)
            }
            Text(model.todayBlocks.isEmpty ? "可以安排自己的时间" : "好好休息")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }

    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private var weekdayLabel: String {
        let key = ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
        switch key {
        case "mon": return "周一"
        case "tue": return "周二"
        case "wed": return "周三"
        case "thu": return "周四"
        case "fri": return "周五"
        case "sat": return "周六"
        default: return "周日"
        }
    }


}
