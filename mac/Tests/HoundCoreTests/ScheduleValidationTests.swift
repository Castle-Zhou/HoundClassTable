import Foundation
import HoundCore
import XCTest

/// 公开校验入口、严格周次解析与 maxSpan 的单元测试。
final class ScheduleValidationTests: XCTestCase {

    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    private func highSchoolSchedule() throws -> Schedule {
        let url = fixturesDir.appending(path: "high-school.schedule.jsonc")
        return try parseSchedule(jsonc: String(contentsOf: url, encoding: .utf8))
    }

    func testParseWeeksStrictAcceptsValidSpecs() throws {
        XCTAssertEqual(try parseWeeksStrict("1-8,10,12-16"),
                       [1...8, 10...10, 12...16])
        XCTAssertEqual(try parseWeeksStrict(" 3 "), [3...3])
        XCTAssertEqual(try parseWeeksStrict("1 - 2"), [1...2])
        XCTAssertEqual(try parseWeeksStrict("1,2,3"), [1...1, 2...2, 3...3])
    }

    func testParseWeeksStrictRejectsInvalidSpecs() {
        let invalid = ["", "   ", "0", "1-0", "5-3", "-3", "1-", "a",
                       "1,,2", "1-2-3", "1.5", ",1", "1,"]
        for spec in invalid {
            XCTAssertThrowsError(try parseWeeksStrict(spec), "应拒绝: \(spec)") { error in
                XCTAssertEqual(error as? ScheduleEditError, .invalidWeeks(spec),
                               "spec: \(spec)")
            }
        }
    }

    func testMaxSpanStopsAtInterruptingBreak() throws {
        let schedule = try highSchoolSchedule()

        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "p1"), 4)
        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "p3"), 2)
        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "p4"), 1)
        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "p7"), 1)

        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "winter", slotId: "p3"), 2)
    }

    func testMaxSpanReturnsZeroForInvalidAnchorOrLayout() throws {
        let schedule = try highSchoolSchedule()

        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "recess"), 0,
                       "break 不能作为锚点")
        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "regular", slotId: "missing"), 0)
        XCTAssertEqual(maxSpan(schedule: schedule, layoutId: "summer", slotId: "p1"), 0)
    }

    func testValidateScheduleRejectsSpanAcrossInterruptingBreak() throws {
        var schedule = try highSchoolSchedule()
        XCTAssertNoThrow(try validateSchedule(schedule))

        // 把普通短课间改成打断型 break 后，p3 的 span: 2 不再合法
        schedule.timeLayouts["regular"]?.entries[3].interruptsSpan = nil

        XCTAssertThrowsError(try validateSchedule(schedule)) { error in
            guard let scheduleError = error as? ScheduleError else {
                return XCTFail("期望 ScheduleError，实际: \(error)")
            }
            guard case let .spanCrossesInterruptingBreak(dayKey, slotId, layoutId, breakId)
                = scheduleError else {
                return XCTFail("期望 spanCrossesInterruptingBreak，实际: \(scheduleError)")
            }
            XCTAssertEqual(dayKey, "mon")
            XCTAssertEqual(slotId, "p3")
            XCTAssertEqual(layoutId, "regular")
            XCTAssertEqual(breakId, "recess")
        }
    }

    func testValidateScheduleRejectsMissingDefaultLayout() throws {
        var schedule = try highSchoolSchedule()
        schedule.meta.defaultTimeLayout = "missing"

        XCTAssertThrowsError(try validateSchedule(schedule)) { error in
            XCTAssertEqual(error as? ScheduleError, .missingDefaultTimeLayout("missing"))
        }
    }
}
