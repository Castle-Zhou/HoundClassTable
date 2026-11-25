import Foundation
import HoundCore
import XCTest

/// 序列化：确定性格式、默认值省略、key 排序与 parse → serialize → parse 往返。
final class SerializerTests: XCTestCase {

    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    private func fixture(_ name: String) throws -> String {
        try String(contentsOf: fixturesDir.appending(path: name), encoding: .utf8)
    }

    /// parse → serialize → parse 模型相等，且再次 serialize 逐字节一致。
    @discardableResult
    private func assertRoundTrip(_ text: String,
                                 file: StaticString = #filePath,
                                 line: UInt = #line) throws -> String {
        let first = try parseSchedule(jsonc: text)
        let serialized = serializeSchedule(first)
        let second = try parseSchedule(jsonc: serialized)
        XCTAssertEqual(first, second, "round-trip 后模型应相等", file: file, line: line)
        XCTAssertEqual(serializeSchedule(second), serialized,
                       "再次序列化应逐字节一致", file: file, line: line)
        return serialized
    }

    private func assertOrder(_ first: String, _ second: String, in text: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        guard let firstRange = text.range(of: first), let secondRange = text.range(of: second) else {
            return XCTFail("找不到 \(first) 或 \(second)", file: file, line: line)
        }
        XCTAssertLessThan(firstRange.lowerBound, secondRange.lowerBound,
                          "\(first) 应排在 \(second) 之前", file: file, line: line)
    }

    func testRoundTripHighSchoolFixture() throws {
        let serialized = try assertRoundTrip(try fixture("high-school.schedule.jsonc"))

        let headerLines = serialized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(3)
            .map(String.init)
        XCTAssertEqual(headerLines, [
            "// HoundClassTable 课表",
            "// 由 HoundClassTable 保存；手写修改后可直接重新加载。",
            "{",
        ])
        XCTAssertTrue(serialized.contains("\"interruptsSpan\": false"))
        XCTAssertTrue(serialized.contains("\"interruptsSpan\": true"))
        XCTAssertFalse(serialized.contains("\"span\": 1"))
        XCTAssertTrue(serialized.contains("\"span\": 2"))
        XCTAssertFalse(serialized.contains("\"p4\": []"), "空规则格子不应输出")
        XCTAssertFalse(serialized.contains("\"p6\": []"), "空规则格子不应输出")
    }

    func testRoundTripUniversityFixture() throws {
        _ = try assertRoundTrip(try fixture("university.schedule.jsonc"))
    }

    func testSubjectShortNameRoundTrip() throws {
        let schedule = Schedule(
            meta: .init(name: "简称测试", semesterStart: "2025-09-01",
                        defaultTimeLayout: "regular"),
            timeLayouts: ["regular": .init(name: "常规作息", entries: [
                .init(id: "p1", name: "第1节", type: .class, start: "08:00", end: "08:45"),
            ])],
            subjects: [
                "programming": .init(name: "程序设计基础", color: "#50A14F",
                                     teacher: "李老师", shortName: "程序设计"),
                "math": .init(name: "数学", color: "#2980B9", shortName: ""),
            ],
            grid: ["mon": ["p1": [Schedule.Rule(weeks: "1-16", subject: "programming")]]]
        )

        let serialized = serializeSchedule(schedule)
        XCTAssertTrue(serialized.contains(
            "\"programming\": { \"name\": \"程序设计基础\", \"shortName\": \"程序设计\", "
                + "\"color\": \"#50A14F\", \"teacher\": \"李老师\" }"
        ))
        XCTAssertTrue(serialized.contains(
            "\"math\": { \"name\": \"数学\", \"color\": \"#2980B9\" }"
        ))
        XCTAssertEqual(serialized.components(separatedBy: "\"shortName\"").count - 1, 1,
                       "只有非空简称才写出")

        let reparsed = try parseSchedule(jsonc: serialized)
        XCTAssertEqual(reparsed.subjects["programming"]?.shortName, "程序设计")
        XCTAssertNil(reparsed.subjects["math"]?.shortName, "空简称应视为未设置")
        _ = try assertRoundTrip(serialized)
    }

    func testHandWrittenSpanAndBreakRoundTrip() throws {
        let text = """
        {
          "formatVersion": 2,
          "meta": {
            "name": "连堂测试",
            "semesterStart": "2025-09-01",
            "defaultTimeLayout": "regular"
          },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45", "interruptsSpan": true },
                { "id": "recess", "name": "短课间", "type": "break", "start": "08:45", "end": "08:55", "interruptsSpan": false },
                { "id": "p2", "name": "第2节", "type": "class", "start": "08:55", "end": "09:40" },
                { "id": "lunch", "name": "午餐", "type": "break", "start": "09:40", "end": "10:30" },
                { "id": "p3", "name": "第3节", "type": "class", "start": "10:30", "end": "11:15" }
              ]
            }
          },
          "subjects": {
            "math": { "name": "数学", "color": "#2980B9" },
            "physics": { "name": "物理", "color": "#8E44AD", "teacher": "李老师" }
          },
          "grid": {
            "mon": {
              "p1": [
                { "weeks": "1-8", "subject": "math", "span": 1 },
                { "weeks": "9-16", "subject": "physics", "span": 2 }
              ],
              "p3": [ { "weeks": "1-16", "weekParity": "even", "subject": "math" } ]
            }
          }
        }
        """

        let parsed = try parseSchedule(jsonc: text)
        let layout = try XCTUnwrap(parsed.timeLayouts["regular"])
        XCTAssertNil(layout.entries[0].interruptsSpan, "class 上的显式 true 应归一为 nil")
        XCTAssertEqual(layout.entries[1].interruptsSpan, false)
        XCTAssertNil(layout.entries[3].interruptsSpan, "break 的默认 true 应归一为 nil")

        let rules = try XCTUnwrap(parsed.grid["mon"]?["p1"])
        XCTAssertEqual(rules.count, 2)
        XCTAssertNil(rules[0].span, "span == 1 应归一为 nil")
        XCTAssertEqual(rules[1].span, 2)

        let serialized = try assertRoundTrip(text)
        XCTAssertTrue(serialized.contains("\"span\": 2"))
        XCTAssertFalse(serialized.contains("\"span\": 1"))
        XCTAssertTrue(serialized.contains("\"interruptsSpan\": false"))
        XCTAssertTrue(serialized.contains("\"interruptsSpan\": true"))
    }

    func testDeterministicOrderingAndDefaultOmission() throws {
        let schedule = Schedule(
            meta: .init(name: "顺序测试", semesterStart: "2025-09-01",
                        defaultTimeLayout: "regular"),
            timeLayouts: [
                "winter": .init(name: "冬季作息", entries: [
                    .init(id: "z1", name: "第1节", type: .class, start: "08:10", end: "08:55"),
                    .init(id: "a1", name: "第2节", type: .class, start: "09:10", end: "09:55"),
                ]),
                "regular": .init(name: "常规作息", entries: [
                    .init(id: "z1", name: "第1节", type: .class, start: "08:00", end: "08:45"),
                    .init(id: "a1", name: "第2节", type: .class, start: "09:00", end: "09:45"),
                ]),
            ],
            subjects: [
                "zebra": .init(name: "Z", color: "#000000"),
                "apple": .init(name: "A", color: "#FFFFFF", teacher: "T", location: "L"),
            ],
            grid: [
                "wed": ["z1": [Schedule.Rule(weeks: "1", subject: "zebra")]],
                "mon": [
                    "z1": [Schedule.Rule(weeks: "1-2", subject: "apple", span: 2)],
                    "a1": [Schedule.Rule(weeks: "1-2", subject: "zebra")],
                    "m1": [Schedule.Rule(weeks: "3", subject: "apple", span: 1)],
                    "p9": [],
                ],
            ]
        )

        let serialized = serializeSchedule(schedule)
        XCTAssertTrue(serialized.hasPrefix("// HoundClassTable 课表\n"))
        XCTAssertNil(serialized.range(of: #",\s*[}\]]"#, options: .regularExpression),
                     "不应出现尾逗号")

        assertOrder("\n    \"regular\": {", "\n    \"winter\": {", in: serialized)
        assertOrder("\n    \"apple\":", "\n    \"zebra\":", in: serialized)

        let gridStart = try XCTUnwrap(serialized.range(of: "  // 课表网格"))
        let gridText = String(serialized[gridStart.lowerBound...])
        assertOrder("\n    \"mon\": {", "\n    \"wed\": {", in: gridText)
        assertOrder("\n      \"z1\":", "\n      \"a1\":", in: gridText)
        assertOrder("\n      \"a1\":", "\n      \"m1\":", in: gridText)
        XCTAssertFalse(gridText.contains("\"p9\""), "空规则格子不应输出")
        XCTAssertFalse(serialized.contains("\"span\": 1"))

        let reparsed = try parseSchedule(jsonc: serialized)
        XCTAssertNil(reparsed.grid["mon"]?["p9"])
        XCTAssertEqual(reparsed.timeLayouts["regular"]?.entries.map(\.id), ["z1", "a1"])
        XCTAssertEqual(reparsed.grid["mon"]?["z1"]?.first?.span, 2)
        XCTAssertNil(reparsed.grid["mon"]?["m1"]?.first?.span)
    }

    func testStringEscapingRoundTrip() throws {
        let tricky = "语文 \"A\"\\\n\t课\u{01}😀"
        let schedule = Schedule(
            meta: .init(name: tricky, semesterStart: "2025-09-01",
                        defaultTimeLayout: "regular"),
            timeLayouts: ["regular": .init(name: "常规", entries: [
                .init(id: "p1", name: "第1节", type: .class, start: "08:00", end: "08:45"),
            ])],
            subjects: [
                "sub\"ject": .init(name: tricky, color: "#123456",
                                   teacher: tricky, location: tricky),
            ],
            grid: ["mon": ["p1": [
                Schedule.Rule(weeks: "1-2", subject: "sub\"ject", location: tricky),
            ]]]
        )

        let serialized = serializeSchedule(schedule)
        XCTAssertTrue(serialized.contains("\\\"A\\\""))
        XCTAssertTrue(serialized.contains("\\\\"))
        XCTAssertTrue(serialized.contains("\\n"))
        XCTAssertTrue(serialized.contains("\\t"))
        XCTAssertTrue(serialized.contains("\\u0001"))

        let reparsed = try parseSchedule(jsonc: serialized)
        XCTAssertEqual(reparsed.meta.name, tricky)
        XCTAssertEqual(reparsed.subjects["sub\"ject"]?.name, tricky)
        XCTAssertEqual(reparsed.subjects["sub\"ject"]?.teacher, tricky)
        XCTAssertEqual(reparsed.grid["mon"]?["p1"]?.first?.location, tricky)
    }
}
