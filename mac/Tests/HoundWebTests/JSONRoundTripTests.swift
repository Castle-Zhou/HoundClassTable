import Foundation
import HoundCore
import XCTest

final class JSONRoundTripTests: XCTestCase {
    /// mac/Tests/HoundWebTests/ 上溯到仓库根，再进 shared/fixtures。
    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    private func loadSchedule(_ name: String) throws -> Schedule {
        let url = fixturesDir.appending(path: name)
        let text = try String(contentsOf: url, encoding: .utf8)
        return try parseSchedule(jsonc: text)
    }

    func testHighSchoolScheduleJSONRoundTrip() throws {
        let schedule = try loadSchedule("high-school.schedule.jsonc")

        let data = try JSONEncoder().encode(schedule)
        let decoded = try JSONDecoder().decode(Schedule.self, from: data)
        XCTAssertEqual(decoded, schedule)

        let reloaded = try parseSchedule(jsonc: String(decoding: data, as: UTF8.self))
        XCTAssertEqual(reloaded, schedule)

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(object["meta"])
        XCTAssertNotNil(object["timeLayouts"])
        XCTAssertNotNil(object["dayLayouts"])
        XCTAssertNotNil(object["subjects"])
        XCTAssertNotNil(object["grid"])
    }

    func testNowResultJSONRoundTrip() throws {
        let schedule = try loadSchedule("high-school.schedule.jsonc")
        let instant = try XCTUnwrap(
            ScheduleInstant(iso8601: "2025-09-01T10:20:00+08:00")
        )
        let result = currentAndNext(schedule: schedule, at: instant)

        XCTAssertEqual(result.week, 1)
        XCTAssertEqual(result.current?.subject, "physics")
        XCTAssertEqual(result.current?.blockStart, "p3")
        XCTAssertEqual(result.current?.span, 2)
        XCTAssertEqual(result.next?.subject, "english")

        let data = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(NowResult.self, from: data)
        XCTAssertEqual(decoded, result)

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(object["currentBreak"] is NSNull)
        XCTAssertNotNil(object["current"])
        XCTAssertNotNil(object["next"])
    }

    func testNowResultWithNoCurrentKeepsExplicitNulls() throws {
        let schedule = try loadSchedule("high-school.schedule.jsonc")
        let instant = try XCTUnwrap(
            ScheduleInstant(iso8601: "2025-09-01T18:00:00+08:00")
        )
        let result = currentAndNext(schedule: schedule, at: instant)

        XCTAssertNil(result.current)
        XCTAssertNil(result.currentBreak)

        let data = try JSONEncoder().encode(result)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertTrue(object["current"] is NSNull)
        XCTAssertTrue(object["currentBreak"] is NSNull)
        XCTAssertTrue(object["next"] is NSNull)

        let decoded = try JSONDecoder().decode(NowResult.self, from: data)
        XCTAssertEqual(decoded, result)
    }
}
