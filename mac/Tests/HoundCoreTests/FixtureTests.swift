import Foundation
import HoundCore
import XCTest

/// 对照 shared/fixtures/expected.json 全量 case 逐字段比对。
final class FixtureTests: XCTestCase {

    struct ExpectedFile: Decodable {
        struct Case: Decodable {
            var file: String
            var at: String
            /// 可选的时间表 id；省略时使用课表的 defaultTimeLayout。
            var layout: String?
            var expect: NowResult
        }
        var cases: [Case]
    }

    /// mac/Tests/HoundCoreTests/ 上溯到仓库根，再进 shared/fixtures。
    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    func testExpectedCases() throws {
        let expectedURL = fixturesDir.appending(path: "expected.json")
        let expectedData = try Data(contentsOf: expectedURL)
        let expected = try JSONDecoder().decode(ExpectedFile.self, from: expectedData)
        XCTAssertEqual(expected.cases.count, 31, "fixture 数量变化时请同步更新测试")

        // 课表按文件名缓存，避免重复解析
        var schedules: [String: Schedule] = [:]

        for (index, testCase) in expected.cases.enumerated() {
            let schedule = try schedules.testAndSet(testCase.file) {
                let url = fixturesDir.appending(path: testCase.file)
                return try parseSchedule(jsonc: String(contentsOf: url, encoding: .utf8))
            }
            guard let instant = ScheduleInstant(iso8601: testCase.at) else {
                XCTFail("case \(index): 无法解析 at = \(testCase.at)")
                continue
            }

            let result = currentAndNext(schedule: schedule, at: instant, layoutId: testCase.layout)
            let label = "case \(index) (\(testCase.file) @ \(testCase.at))"
            XCTAssertEqual(result.week, testCase.expect.week, "\(label): week")
            XCTAssertEqual(result.current, testCase.expect.current, "\(label): current")
            XCTAssertEqual(result.currentBreak, testCase.expect.currentBreak, "\(label): currentBreak")
            XCTAssertEqual(result.next, testCase.expect.next, "\(label): next")

            for entry in [result.current, result.next].compactMap({ $0 }) {
                XCTAssertFalse(entry.blockStart.isEmpty, "\(label): blockStart 不能为空")
                XCTAssertGreaterThanOrEqual(entry.span, 1, "\(label): span 必须 >= 1")
            }
        }
    }

    func testInvalidSpanAcrossBreakIsRejected() throws {
        let url = fixturesDir.appending(path: "invalid-span-across-break.schedule.jsonc")
        let text = try String(contentsOf: url, encoding: .utf8)

        XCTAssertThrowsError(try parseSchedule(jsonc: text)) { error in
            guard let scheduleError = error as? ScheduleError else {
                return XCTFail("期望 ScheduleError，实际: \(error)")
            }
            guard case let .spanCrossesInterruptingBreak(_, slotId, _, breakId) = scheduleError else {
                return XCTFail("期望连堂跨过打断型 break 的报错，实际: \(scheduleError)")
            }
            XCTAssertEqual(slotId, "p3")
            XCTAssertEqual(breakId, "big-break")
        }
    }
}

extension Dictionary {
    mutating func testAndSet(_ key: Key, make: () throws -> Value) throws -> Value {
        if let cached = self[key] { return cached }
        let value = try make()
        self[key] = value
        return value
    }
}
