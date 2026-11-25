import Foundation
import HoundCore
import XCTest

/// 按星期/节次/周查询的单元测试，覆盖规则优先级、单双周、周次区间与教室覆盖链。
final class ScheduleLookupTests: XCTestCase {

    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    private func universitySchedule() throws -> Schedule {
        let url = fixturesDir.appending(path: "university.schedule.jsonc")
        return try parseSchedule(jsonc: String(contentsOf: url, encoding: .utf8))
    }

    func testRuleSwitchesAtWeekNine() throws {
        let schedule = try universitySchedule()

        let weekOne = classEntry(schedule: schedule, dayKey: "mon", slotIndex: 0, week: 1)
        XCTAssertEqual(weekOne, ClassEntry(slot: 1, subject: "calculus", location: "A-101"))

        let weekNine = classEntry(schedule: schedule, dayKey: "mon", slotIndex: 0, week: 9)
        XCTAssertEqual(weekNine, ClassEntry(slot: 1, subject: "programming", location: "B-203"))
    }

    func testWeekParity() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "mon", slotIndex: 2, week: 1),
            ClassEntry(slot: 3, subject: "english", location: "C-305")
        )
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotIndex: 2, week: 2))
    }

    func testWeekRanges() throws {
        let schedule = try universitySchedule()

        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotIndex: 4, week: 2))
        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "mon", slotIndex: 4, week: 3),
            ClassEntry(slot: 5, subject: "physics", location: nil)
        )
        XCTAssertNotNil(classEntry(schedule: schedule, dayKey: "mon", slotIndex: 4, week: 10))
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotIndex: 4, week: 11))
    }

    func testLocationOverrideAndEmptyCell() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "wed", slotIndex: 1, week: 9),
            ClassEntry(slot: 2, subject: "calculus", location: "A-102")
        )
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "wed", slotIndex: 1, week: 8))
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "tue", slotIndex: 0, week: 1))
    }
}
