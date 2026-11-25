import Foundation
import HoundCore
import XCTest

/// 时间表整体替换与时间点引用计数：成功落地、默认 id 校验、连堂校验、非法输入不落地。
final class TimeLayoutEditorTests: XCTestCase {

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

    func testReplaceTimeLayoutsSuccess() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())

        var layouts = editor.schedule.timeLayouts
        var regular = try XCTUnwrap(layouts["regular"])
        regular.name = "夏季作息"
        regular.entries.removeAll { $0.id == "p7" }
        regular.entries.append(Schedule.TimeEntry(id: "p8", name: "第8节", type: .`class`,
                                                  start: "16:50", end: "17:35"))
        layouts["regular"] = regular

        var winter = try XCTUnwrap(layouts["winter"])
        winter.name = "冬季作息（调整后）"
        layouts["winter"] = winter

        try editor.replaceTimeLayouts(layouts, defaultLayoutId: "winter")

        XCTAssertEqual(editor.schedule.timeLayouts, layouts)
        XCTAssertEqual(editor.schedule.meta.defaultTimeLayout, "winter")
        XCTAssertEqual(editor.schedule.timeLayouts["regular"]?.name, "夏季作息")
        XCTAssertNil(editor.schedule.timeLayouts["regular"]?.entries.first { $0.id == "p7" })
        XCTAssertEqual(editor.schedule.timeLayouts["regular"]?.entries.last?.id, "p8")
        XCTAssertEqual(editor.schedule.timeLayouts["winter"]?.name, "冬季作息（调整后）")
        XCTAssertNoThrow(try validateSchedule(editor.schedule))
    }

    func testReplaceTimeLayoutsWithUnknownDefaultLeavesScheduleUnchanged() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())
        let before = editor.schedule

        XCTAssertThrowsError(
            try editor.replaceTimeLayouts(editor.schedule.timeLayouts,
                                          defaultLayoutId: "missing")
        ) { error in
            XCTAssertEqual(error as? ScheduleError, .missingDefaultTimeLayout("missing"))
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")
    }

    func testReplaceTimeLayoutsRejectsSpanAcrossInterruptingBreak() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())
        let before = editor.schedule

        var layouts = editor.schedule.timeLayouts
        var regular = try XCTUnwrap(layouts["regular"])
        let recessIndex = try XCTUnwrap(regular.entries.firstIndex { $0.id == "recess" })
        regular.entries[recessIndex].interruptsSpan = true
        layouts["regular"] = regular

        XCTAssertThrowsError(try editor.replaceTimeLayouts(layouts,
                                                           defaultLayoutId: "regular")) { error in
            guard let scheduleError = error as? ScheduleError else {
                return XCTFail("期望 ScheduleError，实际: \(error)")
            }
            guard case let .spanCrossesInterruptingBreak(dayKey, slotId, layoutId, breakId)
                = scheduleError else {
                return XCTFail("期望 spanCrossesInterruptingBreak，实际: \(scheduleError)")
            }
            XCTAssertEqual(dayKey, "mon")
            XCTAssertEqual(slotId, "p3")
            XCTAssertEqual(layoutId, "regular")
            XCTAssertEqual(breakId, "recess")
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")

        // 恢复为允许连堂的普通短课间后即可落地
        regular.entries[recessIndex].interruptsSpan = false
        layouts["regular"] = regular
        XCTAssertNoThrow(try editor.replaceTimeLayouts(layouts,
                                                       defaultLayoutId: "regular"))
        XCTAssertEqual(editor.schedule.timeLayouts["regular"]?
            .entries[recessIndex].interruptsSpan, false)
    }

    func testReplaceTimeLayoutsRejectsUnsortedEntries() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())
        let before = editor.schedule

        var layouts = editor.schedule.timeLayouts
        var regular = try XCTUnwrap(layouts["regular"])
        regular.entries.swapAt(0, 1)
        layouts["regular"] = regular

        XCTAssertThrowsError(try editor.replaceTimeLayouts(layouts,
                                                           defaultLayoutId: "regular")) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .timeEntriesNotSorted(layoutId: "regular", entryId: "p1"))
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")
    }

    func testReplaceTimeLayoutsRejectsDuplicateEntryId() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())
        let before = editor.schedule

        var layouts = editor.schedule.timeLayouts
        var regular = try XCTUnwrap(layouts["regular"])
        let duplicate = try XCTUnwrap(regular.entries.first { $0.id == "p2" })
        regular.entries.insert(duplicate, at: 2)
        layouts["regular"] = regular

        XCTAssertThrowsError(try editor.replaceTimeLayouts(layouts,
                                                           defaultLayoutId: "regular")) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .duplicateTimeEntryId(layoutId: "regular", entryId: "p2"))
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")
    }

    func testReplaceTimeLayoutsRejectsInvalidTimeRange() throws {
        var editor = ScheduleEditor(schedule: try highSchoolSchedule())
        let before = editor.schedule

        var layouts = editor.schedule.timeLayouts
        var regular = try XCTUnwrap(layouts["regular"])
        let p1Index = try XCTUnwrap(regular.entries.firstIndex { $0.id == "p1" })
        regular.entries[p1Index].end = regular.entries[p1Index].start
        layouts["regular"] = regular

        XCTAssertThrowsError(try editor.replaceTimeLayouts(layouts,
                                                           defaultLayoutId: "regular")) { error in
            XCTAssertEqual(error as? ScheduleError,
                           .invalidTimeRange(layoutId: "regular", entryId: "p1"))
        }
        XCTAssertEqual(editor.schedule, before, "校验失败时不应落地")
    }

    func testReferenceCountForEntryIdAcrossDays() throws {
        let editor = ScheduleEditor(schedule: try highSchoolSchedule())

        // mon.p3 有单周物理与双周化学两条规则，tue.p3 有一条英语规则
        XCTAssertEqual(editor.referenceCount(forEntryId: "p3"), 3)

        XCTAssertEqual(editor.referenceCount(forEntryId: "p1"), 2)
        XCTAssertEqual(editor.referenceCount(forEntryId: "p6"), 2)
        XCTAssertEqual(editor.referenceCount(forEntryId: "p4"), 0, "空数组格子不计入")
        XCTAssertEqual(editor.referenceCount(forEntryId: "missing"), 0)
    }
}
