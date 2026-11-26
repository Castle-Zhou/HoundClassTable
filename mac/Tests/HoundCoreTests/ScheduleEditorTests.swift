import Foundation
import HoundCore
import XCTest

/// 编辑辅助：成功落地、校验失败不落地、科目引用计数与删除保护。
final class ScheduleEditorTests: XCTestCase {

    /// 大课间（默认打断连堂）位于 p2 与 p3 之间。
    private let editableText = """
    {
      "formatVersion": 2,
      "meta": {
        "name": "编辑测试",
        "semesterStart": "2025-09-01",
        "defaultTimeLayout": "regular"
      },
      "timeLayouts": {
        "regular": {
          "name": "常规作息",
          "entries": [
            { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" },
            { "id": "p2", "name": "第2节", "type": "class", "start": "08:55", "end": "09:40" },
            { "id": "big-break", "name": "大课间", "type": "break", "start": "09:40", "end": "09:50" },
            { "id": "p3", "name": "第3节", "type": "class", "start": "09:50", "end": "10:35" }
          ]
        }
      },
      "subjects": {
        "math": { "name": "数学", "color": "#2980B9" },
        "physics": { "name": "物理", "color": "#8E44AD" }
      },
      "grid": {
        "mon": {
          "p1": [ { "weeks": "1-20", "subject": "math" } ],
          "p3": [ { "weeks": "1-20", "subject": "physics" } ]
        },
        "tue": {
          "p2": [ { "weeks": "1-20", "subject": "math" } ]
        }
      }
    }
    """

    private func makeEditor() throws -> ScheduleEditor {
        try ScheduleEditor(schedule: parseSchedule(jsonc: editableText))
    }

    func testSetRulesSuccess() throws {
        var editor = try makeEditor()
        let rules = [
            Schedule.Rule(weeks: "1-8", subject: "physics", span: 2),
            Schedule.Rule(weeks: "9-20", weekParity: "even", subject: "math",
                          location: "B-1"),
        ]

        try editor.setRules(dayKey: "mon", slotId: "p1", rules: rules)

        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"], rules)
        XCTAssertNoThrow(try validateSchedule(editor.schedule))
    }

    func testSetRulesEmptyArrayRemovesCellAndEmptyDay() throws {
        var editor = try makeEditor()

        try editor.setRules(dayKey: "mon", slotId: "p1", rules: [])
        XCTAssertNil(editor.schedule.grid["mon"]?["p1"])
        XCTAssertNotNil(editor.schedule.grid["mon"]?["p3"], "同一天的其他格子应保留")

        try editor.setRules(dayKey: "mon", slotId: "p3", rules: [])
        XCTAssertNil(editor.schedule.grid["mon"], "空星期应一并移除")
        XCTAssertNotNil(editor.schedule.grid["tue"])
    }

    func testSpanAcrossInterruptingBreakRejectedWithoutMutation() throws {
        var editor = try makeEditor()
        let before = editor.schedule
        let rules = [Schedule.Rule(weeks: "1-20", subject: "math", span: 2)]

        XCTAssertThrowsError(try editor.setRules(dayKey: "mon", slotId: "p2",
                                                 rules: rules)) { error in
            guard let scheduleError = error as? ScheduleError else {
                return XCTFail("期望 ScheduleError，实际: \(error)")
            }
            guard case let .spanCrossesInterruptingBreak(dayKey, slotId, layoutId, breakId)
                = scheduleError else {
                return XCTFail("期望 spanCrossesInterruptingBreak，实际: \(scheduleError)")
            }
            XCTAssertEqual(dayKey, "mon")
            XCTAssertEqual(slotId, "p2")
            XCTAssertEqual(layoutId, "regular")
            XCTAssertEqual(breakId, "big-break")
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")
    }

    func testDeleteReferencedSubjectRejected() throws {
        var editor = try makeEditor()
        let before = editor.schedule

        XCTAssertEqual(editor.referenceCount(forSubject: "math"), 2)
        XCTAssertEqual(editor.referenceCount(forSubject: "physics"), 1)

        XCTAssertThrowsError(try editor.deleteSubject(id: "math")) { error in
            XCTAssertEqual(error as? ScheduleEditError,
                           .subjectInUse(id: "math", count: 2))
        }
        XCTAssertEqual(editor.schedule, before, "删除被拒时不应落地")
    }

    func testDeleteUnreferencedSubjectSucceeds() throws {
        var editor = try makeEditor()
        let art = Schedule.Subject(name: "美术", color: "#FF0000", teacher: "赵老师")

        try editor.upsertSubject(id: "art", subject: art)
        XCTAssertEqual(editor.schedule.subjects["art"], art)
        XCTAssertEqual(editor.referenceCount(forSubject: "art"), 0)

        try editor.deleteSubject(id: "art")
        XCTAssertNil(editor.schedule.subjects["art"])
        XCTAssertNoThrow(try validateSchedule(editor.schedule))
    }

    func testUpsertExistingSubjectSucceeds() throws {
        var editor = try makeEditor()
        let replacement = Schedule.Subject(name: "数学", color: "#111111", teacher: "王老师")

        try editor.upsertSubject(id: "math", subject: replacement)

        XCTAssertEqual(editor.schedule.subjects["math"], replacement)
        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"]?.first?.subject, "math")
    }

    func testMutationsValidateSchedule() throws {
        var broken = try parseSchedule(jsonc: editableText)
        broken.meta.defaultTimeLayout = "missing"
        var editor = ScheduleEditor(schedule: broken)
        let before = editor.schedule

        XCTAssertThrowsError(try editor.upsertSubject(
            id: "art", subject: .init(name: "美术", color: "#FF0000")
        )) { error in
            XCTAssertEqual(error as? ScheduleError, .missingDefaultTimeLayout("missing"))
        }
        XCTAssertEqual(editor.schedule, before)
    }

    // MARK: - 快速排课

    func testApplyDayScheduleReplacesTargetWeeksAndSplitsRules() throws {
        var editor = try makeEditor()

        try editor.applyDaySchedule(dayKey: "mon", weeks: "5", assignments: [
            DayScheduleAssignment(slotId: "p1", subject: "physics"),
            DayScheduleAssignment(slotId: "p2", subject: "math"),
        ])

        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"], [
            Schedule.Rule(weeks: "5", subject: "physics"),
            Schedule.Rule(weeks: "1-4,6-20", subject: "math"),
        ])
        XCTAssertEqual(editor.schedule.grid["mon"]?["p2"],
                       [Schedule.Rule(weeks: "5", subject: "math")], "缺失的格子应创建")
        XCTAssertNil(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                  slotId: "p3", week: 5)?.subject,
                     "未出现在安排中的节在目标周次内清空")
        XCTAssertNoThrow(try validateSchedule(editor.schedule))
    }

    func testApplyDayScheduleCanBreakExistingSpan() throws {
        var editor = try makeEditor()
        try editor.setRules(dayKey: "mon", slotId: "p1", rules: [
            Schedule.Rule(weeks: "1-20", subject: "physics", span: 2),
        ])

        try editor.applyDaySchedule(dayKey: "mon", weeks: "5", assignments: [
            DayScheduleAssignment(slotId: "p1", subject: "physics"),
            DayScheduleAssignment(slotId: "p2", subject: "math"),
        ])

        XCTAssertEqual(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                    slotId: "p2", week: 5)?.subject, "math",
                       "目标周次内应能打断原有连堂")
        XCTAssertEqual(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                    slotId: "p2", week: 6)?.subject, "physics",
                       "其他周次的连堂仍应保留")
        XCTAssertEqual(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                    slotId: "p2", week: 6)?.span, 2)
        XCTAssertNoThrow(try validateSchedule(editor.schedule))
    }

    func testApplyDayScheduleOverridesOnlyTargetWeeks() throws {
        var editor = try makeEditor()

        try editor.applyDaySchedule(dayKey: "mon", weeks: "5", assignments: [
            DayScheduleAssignment(slotId: "p1", subject: "physics"),
        ])

        XCTAssertEqual(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                    slotId: "p1", week: 5)?.subject, "physics")
        XCTAssertEqual(resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                    slotId: "p1", week: 6)?.subject, "math",
                       "目标周之外的旧规则应保留")
    }

    func testApplyDayScheduleKeepsSpanAndNormalizesSingleSpan() throws {
        var editor = try makeEditor()

        try editor.applyDaySchedule(dayKey: "mon", weeks: "9-10", assignments: [
            DayScheduleAssignment(slotId: "p1", subject: "physics", span: 2),
            DayScheduleAssignment(slotId: "p3", subject: "math", span: 1),
        ])

        XCTAssertEqual(editor.schedule.grid["mon"]?["p1"]?.first?.span, 2)
        XCTAssertNil(editor.schedule.grid["mon"]?["p3"]?.first?.span,
                     "span <= 1 应归一化为 nil")

        let covered = resolveEntry(schedule: editor.schedule, dayKey: "mon",
                                   slotId: "p2", week: 9)
        XCTAssertEqual(covered?.blockStart, "p1")
        XCTAssertEqual(covered?.span, 2)
        XCTAssertEqual(covered?.subject, "physics")
    }

    func testApplyDayScheduleRejectsInvalidWeeksWithoutMutation() throws {
        var editor = try makeEditor()
        let before = editor.schedule

        XCTAssertThrowsError(try editor.applyDaySchedule(dayKey: "mon", weeks: "1-x", assignments: [
            DayScheduleAssignment(slotId: "p1", subject: "physics"),
        ])) { error in
            XCTAssertEqual(error as? ScheduleEditError, .invalidWeeks("1-x"))
        }
        XCTAssertEqual(editor.schedule, before, "周次非法时不应落地")
    }

    func testApplyDayScheduleEmptyAssignmentsIsNoOp() throws {
        var editor = try makeEditor()
        let before = editor.schedule

        XCTAssertNoThrow(try editor.applyDaySchedule(dayKey: "mon", weeks: "1-3",
                                                     assignments: []))
        XCTAssertEqual(editor.schedule, before)
    }

    func testApplyDayScheduleRejectsInvalidSpanWithoutMutation() throws {
        var editor = try makeEditor()
        let before = editor.schedule

        XCTAssertThrowsError(try editor.applyDaySchedule(dayKey: "mon", weeks: "1-20", assignments: [
            DayScheduleAssignment(slotId: "p2", subject: "math", span: 2),
        ])) { error in
            guard let scheduleError = error as? ScheduleError,
                  case let .spanCrossesInterruptingBreak(dayKey, slotId, layoutId, breakId)
                  = scheduleError else {
                return XCTFail("期望 spanCrossesInterruptingBreak，实际: \(error)")
            }
            XCTAssertEqual(dayKey, "mon")
            XCTAssertEqual(slotId, "p2")
            XCTAssertEqual(layoutId, "regular")
            XCTAssertEqual(breakId, "big-break")
        }
        XCTAssertEqual(editor.schedule, before, "连堂校验失败时不应落地")
    }
}
