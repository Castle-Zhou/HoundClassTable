import SwiftUI

/// 当前课程块的分段进度条：每个连堂小节各占一段，段间留空隙。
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
        let total = max(1, block.endMinutes - block.startMinutes)

        GeometryReader { geometry in
            HStack(spacing: 3) {
                ForEach(segments) { segment in
                    let fraction = CGFloat(segment.endMinutes - segment.startMinutes)
                        / CGFloat(total)
                    let width = max(4, geometry.size.width * fraction - 3)
                    let fill = progress(for: segment)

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
        .frame(height: height)
    }

    private func progress(for segment: TodayBlockSegment) -> CGFloat {
        if nowMinutes >= segment.endMinutes { return 1 }
        if nowMinutes <= segment.startMinutes { return 0 }
        let duration = max(1, segment.endMinutes - segment.startMinutes)
        return CGFloat(nowMinutes - segment.startMinutes) / CGFloat(duration)
    }
}
