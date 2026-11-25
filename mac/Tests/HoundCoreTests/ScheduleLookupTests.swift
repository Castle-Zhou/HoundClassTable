import Foundation
import HoundCore
import XCTest

/// 按星期/时间点 id/周查询的单元测试，覆盖规则优先级、单双周、周次区间与教室覆盖链。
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

    private func highSchoolSchedule() throws -> Schedule {
        let url = fixturesDir.appending(path: "high-school.schedule.jsonc")
        return try parseSchedule(jsonc: String(contentsOf: url, encoding: .utf8))
    }

    func testRuleSwitchesAtWeekNine() throws {
        let schedule = try universitySchedule()

        let weekOne = classEntry(schedule: schedule, dayKey: "mon", slotId: "p1", week: 1)
        XCTAssertEqual(weekOne,
                       ClassEntry(slot: "p1", slotName: "第1节", subject: "calculus",
                                  location: "A-101"))

        let weekNine = classEntry(schedule: schedule, dayKey: "mon", slotId: "p1", week: 9)
        XCTAssertEqual(weekNine,
                       ClassEntry(slot: "p1", slotName: "第1节", subject: "programming",
                                  location: "B-203"))
    }

    func testWeekParity() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 1),
            ClassEntry(slot: "p3", slotName: "第3节", subject: "english", location: "C-305")
        )
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 2))
    }

    func testWeekRanges() throws {
        let schedule = try universitySchedule()

        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 2))
        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 3),
            ClassEntry(slot: "p5", slotName: "第5节", subject: "physics", location: nil)
        )
        XCTAssertNotNil(classEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 10))
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 11))
    }

    func testLocationOverrideAndEmptyCell() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            classEntry(schedule: schedule, dayKey: "wed", slotId: "p2", week: 9),
            ClassEntry(slot: "p2", slotName: "第2节", subject: "calculus", location: "A-102")
        )
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "wed", slotId: "p2", week: 8))
        XCTAssertNil(classEntry(schedule: schedule, dayKey: "tue", slotId: "p1", week: 1))
    }

    func testWinterLayoutShiftsTimes() throws {
        let schedule = try highSchoolSchedule()
        let at = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T08:05:00+08:00"))

        let regular = currentAndNext(schedule: schedule, at: at)
        XCTAssertEqual(regular.current,
                       ClassEntry(slot: "p1", slotName: "第1节", subject: "chinese",
                                  location: nil))
        XCTAssertEqual(regular.next,
                       ClassEntry(slot: "p2", slotName: "第2节", subject: "math", location: nil))

        let winter = currentAndNext(schedule: schedule, at: at, layoutId: "winter")
        XCTAssertNil(winter.current, "winter 第1节 08:10 才开始")
        XCTAssertEqual(winter.next,
                       ClassEntry(slot: "p1", slotName: "第1节", subject: "chinese",
                                  location: nil))

        let noon = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T12:00:00+08:00"))
        XCTAssertEqual(
            currentAndNext(schedule: schedule, at: noon, layoutId: "winter").currentBreak,
            BreakEntry(id: "lunch", name: "午餐", start: "11:50", end: "13:40")
        )
    }
}
