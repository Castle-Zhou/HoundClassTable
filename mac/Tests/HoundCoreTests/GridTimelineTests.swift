import CoreGraphics
import XCTest
@testable import HoundCore

final class GridTimelineTests: XCTestCase {

    private let regular: [(start: Int, end: Int)] = [
        (510, 555),   // p1 08:30–09:15
        (560, 605),   // p2 09:20–10:05
        (620, 665),   // p3 10:20–11:05
        (670, 715),   // p4 11:10–11:55
        (870, 915),   // p5 14:30–15:15
        (920, 965),   // p6 15:20–16:05
        (980, 1025),  // p7 16:20–17:05
        (1030, 1075), // p8 17:10–17:55
        (1170, 1215), // p9 19:30–20:15
        (1220, 1265), // p10 20:20–21:05
        (1270, 1315), // p11 21:10–21:55
    ]

    func testRegularKeepsShortBreaksCompactAndInsertsLongGaps() throws {
        let timeline = GridTimeline(base: regular, others: [])
        XCTAssertEqual(timeline.segments.count, 11)
        // 5/15 分钟课间高度为 0；午餐 155 分钟、晚餐 95 分钟各 8pt。
        XCTAssertEqual(timeline.totalHeight, CGFloat(11 * 76 + 16), accuracy: 0.001)
        let p5 = try XCTUnwrap(timeline.placement(start: 870, end: 915))
        XCTAssertEqual(p5.top, 312, accuracy: 0.001)
        XCTAssertEqual(p5.height, 76, accuracy: 0.001)
    }

    func testCustomEveningPeriodCreatesOffsetZoneBeforePeriod5() throws {
        let customP4 = (745, 790) // 12:25–13:10
        let timeline = GridTimeline(base: regular, others: [customP4])
        XCTAssertEqual(timeline.segments.count, 12)
        XCTAssertEqual(timeline.totalHeight, CGFloat(12 * 76 + 24), accuracy: 0.001)
        let p4 = try XCTUnwrap(timeline.placement(start: 670, end: 715))
        let custom = try XCTUnwrap(timeline.placement(start: 745, end: 790))
        let p5 = try XCTUnwrap(timeline.placement(start: 870, end: 915))
        XCTAssertEqual(p4.top, 228, accuracy: 0.001)
        XCTAssertEqual(custom.top, 312, accuracy: 0.001)
        XCTAssertEqual(p5.top, 396, accuracy: 0.001)
    }

    func testUserExampleAtomicSegmentsAndCrossBlockSpans() throws {
        // 作息 1：第 1 节 9:00–9:50，第 2 节 10:00–10:50，第 3 节 11:00–11:50
        // 作息 2：第 1 节 9:00–11:30，第 2 节 12:00–13:30
        let base = [(540, 590), (600, 650), (660, 710)]
        let others = [(540, 690), (720, 810)]
        let timeline = GridTimeline(base: base, others: others)

        XCTAssertEqual(
            timeline.segments.map { [$0.start, $0.end] },
            [[540, 590], [600, 650], [660, 690], [690, 710], [720, 810]]
        )
        let scale = CGFloat(76) / 45
        let expectedTotal = CGFloat(50) * scale * 2
            + CGFloat(30) * scale
            + CGFloat(40)
            + CGFloat(90) * scale
        XCTAssertEqual(timeline.totalHeight, expectedTotal, accuracy: 0.01)

        // 作息 2 第 1 节 9:00–11:30 跨前 3 行。
        let longPeriod = try XCTUnwrap(timeline.placement(start: 540, end: 690))
        XCTAssertEqual(longPeriod.top, 0, accuracy: 0.01)
        XCTAssertEqual(longPeriod.height,
                       CGFloat(50) * scale * 2 + CGFloat(30) * scale,
                       accuracy: 0.01)

        // 作息 1 第 3 节 11:00–11:50 跨第 3–4 行。
        let period3 = try XCTUnwrap(timeline.placement(start: 660, end: 710))
        XCTAssertEqual(period3.top, CGFloat(50) * scale * 2, accuracy: 0.01)
        XCTAssertEqual(period3.height,
                       CGFloat(30) * scale + CGFloat(40),
                       accuracy: 0.01)

        // 作息 2 第 2 节 12:00–13:30 占最后一行。
        let period2 = try XCTUnwrap(timeline.placement(start: 720, end: 810))
        XCTAssertEqual(period2.height, CGFloat(90) * scale, accuracy: 0.01)
    }

    func testTrailingOverlapBecomesExtraRow() throws {
        // 基准 0–45；另一个作息 30–60 与基准部分重叠，尾部 45–60 成为额外行。
        let timeline = GridTimeline(base: [(0, 45)], others: [(30, 60)])
        XCTAssertEqual(
            timeline.segments.map { [$0.start, $0.end] },
            [[0, 30], [30, 45], [45, 60]]
        )
        let extended = try XCTUnwrap(timeline.placement(start: 30, end: 60))
        XCTAssertEqual(extended.top, CGFloat(30) * 76 / 45, accuracy: 0.01)
        XCTAssertEqual(extended.height, CGFloat(40 + 40), accuracy: 0.01)
    }

    func testShortClassKeepsMinimumHeight() throws {
        let timeline = GridTimeline(base: [(0, 10)], others: [])
        let segment = try XCTUnwrap(timeline.segments.first)
        XCTAssertEqual(segment.height, 40, accuracy: 0.001)
    }
}
