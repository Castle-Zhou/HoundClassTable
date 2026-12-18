import SwiftUI

/// 当前课程块的分段进度条：每个连堂小节各占一段，段间留空隙。
/// 段宽按每节时长比例分配，但会限制单段占比，避免长连堂把短节压得看不见。
/// 菜单栏面板与主窗口顶部 Banner 共用。
struct CourseProgressBar: View {
    let block: TodayBlock
    let nowMinutes: Int
    let tint: Color
    var height: CGFloat = 8

    var body: some View {
        let segments = block.segments.isEmpty
            ? [TodayBlockSegment(id: block.id,
                                 startMinutes: block.startMinutes,
                                 endMinutes: block.endMinutes)]
            : block.segments

        GeometryReader { geometry in
            let spacing: CGFloat = segments.count > 1 ? 3 : 0
            let available = max(0, geometry.size.width
                - spacing * CGFloat(max(0, segments.count - 1)))
            let widths = segmentWidths(segments, availableWidth: available)
            HStack(spacing: spacing) {
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    let fill = progress(for: segment)

                    Capsule()
                        .fill(tint.opacity(0.18))
                        .frame(width: widths[index])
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
        .frame(height: height)
    }

    /// 先按分钟数比例分配；明显过短的段提升到最小占比，剩余宽度再按比例分给其他段。
    private func segmentWidths(_ segments: [TodayBlockSegment],
                               availableWidth: CGFloat) -> [CGFloat] {
        let count = segments.count
        guard count > 0 else { return [] }
        guard count > 1 else { return [availableWidth] }

        let durations = segments.map {
            CGFloat(max(1, $0.endMinutes - $0.startMinutes))
        }
        let minShare = min(0.20, 0.5 / CGFloat(count))
        let minWidth = availableWidth * minShare

        var widths = [CGFloat](repeating: 0, count: count)
        var free = Set(0..<count)
        var remainingWidth = availableWidth
        var remainingDuration = durations.reduce(0, +)

        while !free.isEmpty {
            let proposed = free.map { index in
                (index, remainingWidth * durations[index] / remainingDuration)
            }
            let tooSmall = proposed.filter { $0.1 < minWidth }
            if tooSmall.isEmpty {
                for (index, width) in proposed {
                    widths[index] = width
                }
                break
            }
            for (index, _) in tooSmall {
                widths[index] = minWidth
                remainingWidth -= minWidth
                remainingDuration -= durations[index]
                free.remove(index)
            }
        }
        return widths
    }

    private func progress(for segment: TodayBlockSegment) -> CGFloat {
        if nowMinutes >= segment.endMinutes { return 1 }
        if nowMinutes <= segment.startMinutes { return 0 }
        let duration = max(1, segment.endMinutes - segment.startMinutes)
        return CGFloat(nowMinutes - segment.startMinutes) / CGFloat(duration)
    }
}
