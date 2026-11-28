import HoundCore
import XCTest

/// semesterStart 不必是周一：第 1 周取它所在周的周一。
final class WeekNumberTests: XCTestCase {

    private func instant(_ iso: String) throws -> ScheduleInstant {
        try XCTUnwrap(ScheduleInstant(iso8601: iso))
    }

    func testMondaySemesterStart() throws {
        let start = "2025-09-01" // 周一
        XCTAssertEqual(weekNumber(at: try instant("2025-09-01T08:00:00+08:00"),
                                  semesterStart: start), 1)
        XCTAssertEqual(weekNumber(at: try instant("2025-09-07T23:59:00+08:00"),
                                  semesterStart: start), 1)
        XCTAssertEqual(weekNumber(at: try instant("2025-09-08T00:00:00+08:00"),
                                  semesterStart: start), 2)
        XCTAssertEqual(weekNumber(at: try instant("2025-10-27T08:00:00+08:00"),
                                  semesterStart: start), 9)
    }

    func testTuesdaySemesterStartAlignsToMonday() throws {
        let start = "2026-09-01" // 周二；第 1 周周一是 2026-08-31
        XCTAssertEqual(weekNumber(at: try instant("2026-08-31T08:00:00+08:00"),
                                  semesterStart: start), 1)
        XCTAssertEqual(weekNumber(at: try instant("2026-09-06T23:59:00+08:00"),
                                  semesterStart: start), 1)
        XCTAssertEqual(weekNumber(at: try instant("2026-09-07T00:00:00+08:00"),
                                  semesterStart: start), 2)
        XCTAssertEqual(weekNumber(at: try instant("2026-11-28T08:00:00+08:00"),
                                  semesterStart: start), 13)
        XCTAssertEqual(weekNumber(at: try instant("2026-11-30T00:00:00+08:00"),
                                  semesterStart: start), 14)
    }

    func testBeforeWeekOneClampsToOne() throws {
        let start = "2026-09-01" // 第 1 周周一 = 2026-08-31
        XCTAssertEqual(weekNumber(at: try instant("2026-08-30T23:59:00+08:00"),
                                  semesterStart: start), 1)
    }
}
