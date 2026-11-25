import Foundation
import HoundCore
import XCTest

/// 时间点开始时间的重排纯函数：保持时长、按开始时间重排、与后一个时间点重叠时收尾。
final class TimeEntryRetimeTests: XCTestCase {

    private func point(_ id: String, _ start: Int, _ end: Int) -> TimePointRange {
        TimePointRange(id: id, startMinutes: start, endMinutes: end)
    }

    func testKeepsDurationAndClipsEndToNextStart() {
        // 08:00-08:40，下一节 08:30 开始；输入 08:05 后结束收到 08:30。
        let entries = [point("a", 8 * 60, 8 * 60 + 40),
                       point("b", 8 * 60 + 30, 9 * 60 + 10)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: 8 * 60 + 5)

        XCTAssertEqual(result, [point("a", 8 * 60 + 5, 8 * 60 + 30),
                                point("b", 8 * 60 + 30, 9 * 60 + 10)])
    }

    func testStartLaterThanOriginalEndKeepsDuration() {
        // 只有一节时，输入晚于原 end 的开始时间不会被旧 end 卡住。
        let entries = [point("a", 8 * 60, 8 * 60 + 40)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: 8 * 60 + 50)

        XCTAssertEqual(result, [point("a", 8 * 60 + 50, 9 * 60 + 30)])
    }

    func testReorderPastNextEntryThenKeepDuration() {
        let entries = [point("a", 8 * 60, 8 * 60 + 40),
                       point("b", 8 * 60 + 50, 9 * 60 + 30)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: 9 * 60)

        XCTAssertEqual(result.map(\.id), ["b", "a"], "应按新的开始时间重排")
        XCTAssertEqual(result[1], point("a", 9 * 60, 9 * 60 + 40))
    }

    func testOverlapWithNextStartKeepsPositiveDuration() {
        // 两节同起点时稳定排序，后一个开始不足以留下原时长，至少保留 1 分钟。
        let entries = [point("a", 8 * 60, 8 * 60 + 40),
                       point("b", 8 * 60 + 50, 9 * 60 + 30)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: 8 * 60 + 50)

        XCTAssertEqual(result.map(\.id), ["a", "b"])
        XCTAssertEqual(result[0], point("a", 8 * 60 + 50, 8 * 60 + 51))
    }

    func testNegativeStartClampsToZero() {
        let entries = [point("a", 8 * 60, 8 * 60 + 40)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: -10)

        XCTAssertEqual(result, [point("a", 0, 40)])
    }

    func testUnknownEntryIdReturnsInputUnchanged() {
        let entries = [point("a", 8 * 60, 8 * 60 + 40)]

        XCTAssertEqual(retimedTimePoints(entries, changeStartOf: "missing", to: 10 * 60),
                       entries)
    }

    func testEndIsKeptWithinDay() {
        let entries = [point("a", 8 * 60, 8 * 60 + 40)]

        let result = retimedTimePoints(entries, changeStartOf: "a", to: 23 * 60 + 30)

        XCTAssertEqual(result, [point("a", 23 * 60 + 30, 23 * 60 + 59)])
    }
}
