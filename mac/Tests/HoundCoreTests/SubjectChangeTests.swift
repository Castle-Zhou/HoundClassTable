import Foundation
import HoundCore
import XCTest

/// 科目 id 改名与批量提交：grid 引用迁移、id 互换、冲突与失败不落地。
final class SubjectChangeTests: XCTestCase {

    private let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "shared/fixtures")

    private func highSchool() throws -> Schedule {
        let url = fixturesDir.appending(path: "high-school.schedule.jsonc")
        return try parseSchedule(jsonc: String(contentsOf: url, encoding: .utf8))
    }

    func testRenameMigratesGridReferences() throws {
        var editor = ScheduleEditor(schedule: try highSchool())
        let subject = try XCTUnwrap(editor.schedule.subjects["chinese"])

        try editor.applySubjectChanges([
            SubjectChange(originalId: "chinese", newId: "literature", subject: subject),
        ])

        XCTAssertNil(editor.schedule.subjects["chinese"])
        XCTAssertEqual(editor.schedule.subjects["literature"], subject)
        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"]?.first?.subject, "literature")
        XCTAssertFalse(editor.schedule.grid.values.flatMap(\.values).flatMap { $0 }
            .contains { $0.subject == "chinese" })
    }

    func testSwapSubjectIds() throws {
        var editor = ScheduleEditor(schedule: try highSchool())
        let chinese = try XCTUnwrap(editor.schedule.subjects["chinese"])
        let math = try XCTUnwrap(editor.schedule.subjects["math"])

        try editor.applySubjectChanges([
            SubjectChange(originalId: "chinese", newId: "math", subject: chinese),
            SubjectChange(originalId: "math", newId: "chinese", subject: math),
        ])

        XCTAssertEqual(editor.schedule.subjects["math"], chinese)
        XCTAssertEqual(editor.schedule.subjects["chinese"], math)
        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"]?.first?.subject, "math")
        XCTAssertEqual(editor.schedule.grid["mon"]?["p2"]?.first?.subject, "chinese")
    }

    func testRenameToExistingUntouchedIdFailsWithoutMutation() throws {
        let original = try highSchool()
        var editor = ScheduleEditor(schedule: original)
        let chinese = try XCTUnwrap(original.subjects["chinese"])

        XCTAssertThrowsError(try editor.applySubjectChanges([
            SubjectChange(originalId: "chinese", newId: "math", subject: chinese),
        ])) { error in
            XCTAssertEqual(error as? ScheduleEditError, .duplicateSubjectId("math"))
        }
        XCTAssertEqual(editor.schedule, original)
    }

    func testEmptySubjectIdFails() throws {
        let original = try highSchool()
        var editor = ScheduleEditor(schedule: original)
        let chinese = try XCTUnwrap(original.subjects["chinese"])

        XCTAssertThrowsError(try editor.applySubjectChanges([
            SubjectChange(originalId: "chinese", newId: "   ", subject: chinese),
        ]))
        XCTAssertEqual(editor.schedule, original)
    }

    func testAddNewSubject() throws {
        var editor = ScheduleEditor(schedule: try highSchool())
        let newSubject = Schedule.Subject(name: "信息技术", color: "#123456",
                                          shortName: "信息")

        try editor.applySubjectChanges([
            SubjectChange(originalId: nil, newId: "it", subject: newSubject),
        ])

        XCTAssertEqual(editor.schedule.subjects["it"], newSubject)
        XCTAssertEqual(editor.schedule.subjects["it"]?.shortName, "信息")
    }
}
