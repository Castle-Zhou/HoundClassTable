import CoreGraphics
import Foundation

/// 周视图的原子时间轴：以默认时间表为基准行，按所有时间表的节次边界切分；
/// 其他时间表中不与基准行重叠的区间（或首尾延伸）成为额外行。
public struct GridTimeline: Equatable {
    public struct Segment: Equatable {
        public let start: Int
        public let end: Int
        public let top: CGFloat
        public let height: CGFloat

        public var duration: Int { end - start }
    }

    public struct Placement: Equatable {
        public let top: CGFloat
        public let height: CGFloat
    }

    /// 默认时间表 45 分钟课堂的参考高度。
    public static let rowHeight: CGFloat = 76
    public static let referenceClassMinutes: CGFloat = 45
    public static let minimumSegmentHeight: CGFloat = 40
    /// 超过这个分钟数的间隔才显示视觉空隙，避免小课间把连堂拆开。
    public static let longGapThresholdMinutes = 20
    public static let longGapHeight: CGFloat = 8

    public let segments: [Segment]
    public let totalHeight: CGFloat

    /// `base` 为默认时间表的 class 区间；`others` 为其他作息使用的 class 区间。
    public init(base: [(start: Int, end: Int)], others: [(start: Int, end: Int)]) {
        let baseIntervals = Self.normalized(base)
        let otherIntervals = Self.normalized(others)

        var cutPoints = Set<Int>()
        for interval in baseIntervals {
            cutPoints.insert(interval.start)
            cutPoints.insert(interval.end)
        }
        for interval in otherIntervals {
            cutPoints.insert(interval.start)
            cutPoints.insert(interval.end)
        }
        let cuts = cutPoints.sorted()

        var raw: [(start: Int, end: Int)] = []

        // 基准行：每个 default 节次按所有边界切分。
        for interval in baseIntervals {
            for piece in Self.split(interval, at: cuts) {
                raw.append(piece)
            }
        }

        // 额外行：不与基准重叠的整体加入；部分重叠只保留首尾延伸部分。
        var extra: [(start: Int, end: Int)] = []
        for interval in otherIntervals {
            let overlapping = baseIntervals.filter {
                $0.start < interval.end && $0.end > interval.start
            }
            if overlapping.isEmpty {
                extra.append(interval)
                continue
            }
            let firstStart = overlapping.map(\.start).min() ?? interval.start
            let lastEnd = overlapping.map(\.end).max() ?? interval.end
            if interval.start < firstStart {
                extra.append((start: interval.start, end: firstStart))
            }
            if interval.end > lastEnd {
                extra.append((start: lastEnd, end: interval.end))
            }
        }
        for interval in Self.merged(extra) {
            for piece in Self.split(interval, at: cuts) {
                raw.append(piece)
            }
        }

        let sorted = raw.sorted {
            $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
        }
        var unique: [(start: Int, end: Int)] = []
        for interval in sorted {
            if let last = unique.last, last.start == interval.start, last.end == interval.end {
                continue
            }
            unique.append(interval)
        }

        var segments: [Segment] = []
        var top: CGFloat = 0
        for (index, interval) in unique.enumerated() {
            if index > 0 {
                let gap = interval.start - unique[index - 1].end
                if gap > Self.longGapThresholdMinutes {
                    top += Self.longGapHeight
                }
            }
            let duration = CGFloat(interval.end - interval.start)
            let height = max(Self.minimumSegmentHeight,
                             duration * Self.rowHeight / Self.referenceClassMinutes)
            segments.append(Segment(start: interval.start, end: interval.end,
                                    top: top, height: height))
            top += height
        }

        self.segments = segments
        self.totalHeight = top
    }

    /// 把 class 区间映射到覆盖它的原子行范围；包含中间被压缩的空隙。
    public func placement(start: Int, end: Int) -> Placement? {
        guard end > start else { return nil }
        let overlapping = segments.filter { $0.start < end && $0.end > start }
        guard let first = overlapping.min(by: { $0.top < $1.top }),
              let last = overlapping.max(by: { $0.top < $1.top })
        else { return nil }
        let top = first.top
        let bottom = last.top + last.height
        return Placement(top: top, height: max(1, bottom - top))
    }

    private static func normalized(_ intervals: [(start: Int, end: Int)]) -> [(start: Int, end: Int)] {
        intervals
            .filter { $0.start < $0.end }
            .sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
    }

    /// 把区间按 cut points 切成原子片段。
    private static func split(
        _ interval: (start: Int, end: Int),
        at cuts: [Int]
    ) -> [(start: Int, end: Int)] {
        let inside = cuts.filter { $0 > interval.start && $0 < interval.end }
        let points = [interval.start] + inside + [interval.end]
        guard points.count >= 2 else { return [] }
        var result: [(start: Int, end: Int)] = []
        for index in 0..<(points.count - 1) {
            let start = points[index]
            let end = points[index + 1]
            if start < end { result.append((start: start, end: end)) }
        }
        return result
    }

    /// 合并重叠或相邻的区间，避免额外行重复。
    private static func merged(_ intervals: [(start: Int, end: Int)]) -> [(start: Int, end: Int)] {
        let sorted = normalized(intervals)
        var result: [(start: Int, end: Int)] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = (start: last.start,
                                            end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }
}
