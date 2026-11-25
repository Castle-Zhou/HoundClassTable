import Foundation
import HoundCore
import XCTest

/// 按星期/时间点 id/周查询的单元测试，覆盖规则优先级、单双周、周次区间、教室覆盖链与连堂。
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

        let weekOne = resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p1", week: 1)
        XCTAssertEqual(weekOne,
                       ClassEntry(slot: "p1", slotName: "第1节", blockStart: "p1", span: 1,
                                  subject: "calculus", location: "A-101"))

        let weekNine = resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p1", week: 9)
        XCTAssertEqual(weekNine,
                       ClassEntry(slot: "p1", slotName: "第1节", blockStart: "p1", span: 1,
                                  subject: "programming", location: "B-203"))
    }

    func testWeekParity() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 1),
            ClassEntry(slot: "p3", slotName: "第3节", blockStart: "p3", span: 1,
                       subject: "english", location: "C-305")
        )
        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 2))
    }

    func testWeekRanges() throws {
        let schedule = try universitySchedule()

        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 2))
        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 3),
            ClassEntry(slot: "p5", slotName: "第5节", blockStart: "p5", span: 1,
                       subject: "physics", location: nil)
        )
        XCTAssertNotNil(resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 10))
        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p5", week: 11))
    }

    func testLocationOverrideAndEmptyCell() throws {
        let schedule = try universitySchedule()

        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "wed", slotId: "p2", week: 9),
            ClassEntry(slot: "p2", slotName: "第2节", blockStart: "p2", span: 1,
                       subject: "calculus", location: "A-102")
        )
        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "wed", slotId: "p2", week: 8))
        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "tue", slotId: "p1", week: 1))
    }

    func testSpanRuleCoversFollowingClassSlot() throws {
        let schedule = try highSchoolSchedule()

        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 1),
            ClassEntry(slot: "p3", slotName: "第3节", blockStart: "p3", span: 2,
                       subject: "physics", location: nil)
        )
        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p4", week: 1),
            ClassEntry(slot: "p4", slotName: "第4节", blockStart: "p3", span: 2,
                       subject: "physics", location: nil)
        )
    }

    func testSpanRuleMissOnEvenWeekFallsBackToOwnRules() throws {
        let schedule = try highSchoolSchedule()

        XCTAssertEqual(
            resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p3", week: 2),
            ClassEntry(slot: "p3", slotName: "第3节", blockStart: "p3", span: 1,
                       subject: "chemistry", location: nil)
        )
        XCTAssertNil(resolveEntry(schedule: schedule, dayKey: "mon", slotId: "p4", week: 2))
    }

    func testNextSkipsRemainingSlotsOfSpanBlock() throws {
        let schedule = try highSchoolSchedule()

        let firstPeriod = currentAndNext(
            schedule: schedule,
            at: try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T10:20:00+08:00"))
        )
        XCTAssertEqual(firstPeriod.current,
                       ClassEntry(slot: "p3", slotName: "第3节", blockStart: "p3", span: 2,
                                  subject: "physics", location: nil))
        XCTAssertEqual(firstPeriod.next,
                       ClassEntry(slot: "p5", slotName: "第5节", blockStart: "p5", span: 1,
                                  subject: "english", location: nil))

        let secondPeriod = currentAndNext(
            schedule: schedule,
            at: try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T11:00:00+08:00"))
        )
        XCTAssertEqual(secondPeriod.current,
                       ClassEntry(slot: "p4", slotName: "第4节", blockStart: "p3", span: 2,
                                  subject: "physics", location: nil))
        XCTAssertEqual(secondPeriod.next?.slot, "p5")
    }

    func testShortBreakInsideSpanBlockResolvesNextToBlockSlot() throws {
        let schedule = try highSchoolSchedule()
        let at = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T10:50:00+08:00"))
        let result = currentAndNext(schedule: schedule, at: at)

        XCTAssertNil(result.current)
        XCTAssertEqual(result.currentBreak,
                       BreakEntry(id: "recess", name: "第3-4节课间",
                                  start: "10:45", end: "10:55"))
        XCTAssertEqual(result.next,
                       ClassEntry(slot: "p4", slotName: "第4节", blockStart: "p3", span: 2,
                                  subject: "physics", location: nil))
    }

    func testWinterLayoutShiftsTimes() throws {
        let schedule = try highSchoolSchedule()
        let at = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T08:05:00+08:00"))

        let regular = currentAndNext(schedule: schedule, at: at)
        XCTAssertEqual(regular.current,
                       ClassEntry(slot: "p1", slotName: "第1节", blockStart: "p1", span: 1,
                                  subject: "chinese", location: nil))
        XCTAssertEqual(regular.next,
                       ClassEntry(slot: "p2", slotName: "第2节", blockStart: "p2", span: 1,
                                  subject: "math", location: nil))

        let winter = currentAndNext(schedule: schedule, at: at, layoutId: "winter")
        XCTAssertNil(winter.current, "winter 第1节 08:10 才开始")
        XCTAssertEqual(winter.next,
                       ClassEntry(slot: "p1", slotName: "第1节", blockStart: "p1", span: 1,
                                  subject: "chinese", location: nil))

        let noon = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-01T12:00:00+08:00"))
        XCTAssertEqual(
            currentAndNext(schedule: schedule, at: noon, layoutId: "winter").currentBreak,
            BreakEntry(id: "lunch", name: "午餐", start: "11:50", end: "13:40")
        )
    }
}
