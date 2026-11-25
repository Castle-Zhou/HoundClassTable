import Foundation
import HoundCore
import XCTest

/// dayLayouts：当天时间表选择、规则顺序与回退、解析校验、序列化往返。
final class DayLayoutTests: XCTestCase {

    /// mac/Tests/HoundCoreTests/ 上溯到仓库根，再进 shared/fixtures。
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

    /// 三套作息只在第 1 节的时间与显示名上不同，便于断言当天实际选中哪一套。
    private func layoutSchedule(dayLayouts: [String: [Schedule.DayLayoutRule]]) -> Schedule {
        func layout(_ name: String, start: String, end: String) -> Schedule.TimeLayout {
            Schedule.TimeLayout(name: name, entries: [
                .init(id: "p1", name: "\(name)第1节", type: .class, start: start, end: end),
            ])
        }

        return Schedule(
            meta: .init(name: "按星期选择作息", semesterStart: "2025-09-01",
                        defaultTimeLayout: "regular"),
            timeLayouts: [
                "regular": layout("常规", start: "08:00", end: "08:45"),
                "winter": layout("冬季", start: "08:10", end: "08:55"),
                "summer": layout("夏季", start: "08:20", end: "09:05"),
            ],
            dayLayouts: dayLayouts,
            subjects: ["math": .init(name: "数学", color: "#2980B9")],
            grid: ["mon": ["p1": [Schedule.Rule(weeks: "1-20", subject: "math")]]]
        )
    }

    func testLayoutIdUsesFirstMatchingRuleAndFallsBack() throws {
        let schedule = layoutSchedule(dayLayouts: [
            "mon": [
                .init(weeks: "1-18", weekParity: "even", layout: "winter"),
                .init(weeks: "9-18", layout: "summer"),
                .init(weeks: "1-18", layout: "regular"),
            ],
            "wed": [],
        ])

        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "mon", week: 2), "winter",
                       "双周命中第一条规则，不应被后面的规则覆盖")
        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "mon", week: 9), "summer",
                       "第一条 parity 不符时命中第二条")
        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "mon", week: 1), "regular",
                       "前两条不命中时按顺序取第三条")
        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "mon", week: 19), "regular",
                       "所有规则都未命中时回退默认")
        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "tue", week: 2), "regular",
                       "该天未配置时回退默认")
        XCTAssertEqual(layoutId(schedule: schedule, dayKey: "wed", week: 2), "regular",
                       "空规则数组与未配置等价")
    }

    func testCurrentAndNextUsesDayLayoutAndExplicitLayoutWins() throws {
        let schedule = layoutSchedule(dayLayouts: [
            "mon": [
                .init(weeks: "1-18", weekParity: "even", layout: "winter"),
                .init(weeks: "9-18", layout: "summer"),
            ],
        ])

        // 第 2 周周一 08:15：命中 winter，第 1 节 08:10 已开始
        let weekTwo = try XCTUnwrap(ScheduleInstant(iso8601: "2025-09-08T08:15:00+08:00"))
        let winter = currentAndNext(schedule: schedule, at: weekTwo)
        XCTAssertEqual(winter.week, 2)
        XCTAssertEqual(winter.current,
                       ClassEntry(slot: "p1", slotName: "冬季第1节", blockStart: "p1", span: 1,
                                  subject: "math", location: nil))

        // 第 9 周周一 08:15：命中 summer，第 1 节 08:20 才开始
        let weekNine = try XCTUnwrap(ScheduleInstant(iso8601: "2025-10-27T08:15:00+08:00"))
        let summer = currentAndNext(schedule: schedule, at: weekNine)
        XCTAssertEqual(summer.week, 9)
        XCTAssertNil(summer.current)
        XCTAssertEqual(summer.next,
                       ClassEntry(slot: "p1", slotName: "夏季第1节", blockStart: "p1", span: 1,
                                  subject: "math", location: nil))

        // 显式 layoutId 优先于 dayLayouts：同一时刻按 regular 求值
        let explicit = currentAndNext(schedule: schedule, at: weekNine, layoutId: "regular")
        XCTAssertEqual(explicit.current,
                       ClassEntry(slot: "p1", slotName: "常规第1节", blockStart: "p1", span: 1,
                                  subject: "math", location: nil))
    }

    func testDayLayoutAppliesToCurrentBreak() throws {
        let schedule = try highSchoolSchedule()
        // 第 10 周周一命中 winter：午餐 11:50-13:40，而不是 regular 的 11:40-13:30
        let at = try XCTUnwrap(ScheduleInstant(iso8601: "2025-11-03T12:00:00+08:00"))
        let result = currentAndNext(schedule: schedule, at: at)

        XCTAssertEqual(result.week, 10)
        XCTAssertEqual(result.currentBreak,
                       BreakEntry(id: "lunch", name: "午餐", start: "11:50", end: "13:40"))
        XCTAssertEqual(result.next?.slot, "p5")
    }

    func testParseRejectsUnknownDayLayoutLayout() throws {
        let text = """
        {
          "formatVersion": 2,
          "meta": {
            "name": "非法 dayLayouts",
            "semesterStart": "2025-09-01",
            "defaultTimeLayout": "regular"
          },
          "dayLayouts": {
            "mon": [ { "weeks": "1-8", "layout": "missing" } ]
          },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" }
              ]
            }
          },
          "subjects": {
            "math": { "name": "数学", "color": "#2980B9" }
          },
          "grid": {
            "mon": { "p1": [ { "weeks": "1-20", "subject": "math" } ] }
          }
        }
        """

        XCTAssertThrowsError(try parseSchedule(jsonc: text)) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .missingDayLayoutLayout(dayKey: "mon", layoutId: "missing"))
        }
    }

    func testValidationRejectsInvalidDayKeyParityAndWeeks() throws {
        var schedule = try highSchoolSchedule()

        schedule.dayLayouts = ["monday": [.init(weeks: "1", layout: "winter")]]
        XCTAssertThrowsError(try validateSchedule(schedule)) { error in
            XCTAssertEqual(error as? ScheduleError, .invalidDayLayoutDayKey("monday"))
        }

        schedule.dayLayouts = [
            "mon": [.init(weeks: "1", weekParity: "sometimes", layout: "winter")],
        ]
        XCTAssertThrowsError(try validateSchedule(schedule)) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .invalidDayLayoutWeekParity(dayKey: "mon",
                                                       weekParity: "sometimes"))
        }

        schedule.dayLayouts = ["mon": [.init(weeks: "1-", layout: "winter")]]
        XCTAssertThrowsError(try validateSchedule(schedule)) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .invalidDayLayoutWeeks(dayKey: "mon", weeks: "1-"))
        }
    }

    func testHighSchoolFixtureDayLayoutsRoundTrip() throws {
        let parsed = try highSchoolSchedule()
        XCTAssertEqual(parsed.dayLayouts["mon"],
                       [.init(weeks: "9-18", layout: "winter")])

        let serialized = serializeSchedule(parsed)
        XCTAssertTrue(serialized.contains("""
          "dayLayouts": {
            "mon": [
              { "weeks": "9-18", "layout": "winter" }
            ]
          }
        """))

        let reparsed = try parseSchedule(jsonc: serialized)
        XCTAssertEqual(reparsed, parsed)
        XCTAssertEqual(serializeSchedule(reparsed), serialized)
    }

    func testSerializerOrdersDaysAndKeepsRuleOrder() throws {
        let schedule = layoutSchedule(dayLayouts: [
            "tue": [.init(weeks: "1-18", layout: "winter")],
            "mon": [
                .init(weeks: "1-8", layout: "regular"),
                .init(weeks: "9-18", weekParity: "odd", layout: "winter"),
            ],
        ])

        let serialized = serializeSchedule(schedule)
        let monRange = try XCTUnwrap(serialized.range(of: "\n    \"mon\": ["))
        let tueRange = try XCTUnwrap(serialized.range(of: "\n    \"tue\": ["))
        XCTAssertLessThan(monRange.lowerBound, tueRange.lowerBound,
                          "dayLayouts 的星期应按 mon...sun 输出")

        let firstRule = try XCTUnwrap(serialized.range(
            of: "{ \"weeks\": \"1-8\", \"layout\": \"regular\" }"))
        let secondRule = try XCTUnwrap(serialized.range(
            of: "{ \"weeks\": \"9-18\", \"weekParity\": \"odd\", \"layout\": \"winter\" }"))
        XCTAssertLessThan(firstRule.lowerBound, secondRule.lowerBound,
                          "规则应保持数组顺序")

        let dayLayoutsStart = try XCTUnwrap(serialized.range(of: "  \"dayLayouts\": {"))
        let subjectsStart = try XCTUnwrap(serialized.range(of: "  \"subjects\": {"))
        XCTAssertLessThan(dayLayoutsStart.lowerBound, subjectsStart.lowerBound,
                          "dayLayouts 应排在 timeLayouts 之后、subjects 之前")

        let reparsed = try parseSchedule(jsonc: serialized)
        XCTAssertEqual(reparsed, schedule)
        XCTAssertEqual(serializeSchedule(reparsed), serialized)
    }

    func testSerializerOmitsEmptyDayLayoutsAndNormalizesEmptyDays() throws {
        let withoutDayLayouts = layoutSchedule(dayLayouts: [:])
        let serialized = serializeSchedule(withoutDayLayouts)
        XCTAssertFalse(serialized.contains("\"dayLayouts\": {"), "空 dayLayouts 不应输出")
        XCTAssertEqual(try parseSchedule(jsonc: serialized), withoutDayLayouts)

        let withEmptyDay = layoutSchedule(dayLayouts: ["wed": []])
        let reparsed = try parseSchedule(jsonc: serializeSchedule(withEmptyDay))
        XCTAssertNil(reparsed.dayLayouts["wed"], "空规则数组的日期应归一为未配置")
        XCTAssertTrue(reparsed.dayLayouts.isEmpty)
    }
}
