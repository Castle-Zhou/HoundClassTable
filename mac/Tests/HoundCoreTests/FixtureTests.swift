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
        XCTAssertEqual(expected.cases.count, 26, "fixture 数量变化时请同步更新测试")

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
            XCTAssertEqual(result, testCase.expect,
                           "case \(index) (\(testCase.file) @ \(testCase.at))")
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
