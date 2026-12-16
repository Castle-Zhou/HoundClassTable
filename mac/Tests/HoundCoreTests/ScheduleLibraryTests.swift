import Foundation
import HoundCore
import XCTest

/// 多课表库：默认课表、导入、激活记录、同步配置路径与删除。
final class ScheduleLibraryTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appending(path: "HoundClassTableLibraryTests-\(UUID().uuidString)",
                       directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func scheduleText(name: String, semesterStart: String = "2026-09-01") -> String {
        """
        {
          "formatVersion": 2,
          "meta": { "name": "\(name)", "semesterStart": "\(semesterStart)", "defaultTimeLayout": "regular" },
          "timeLayouts": {
            "regular": {
              "name": "常规作息",
              "entries": [
                { "id": "p1", "name": "第1节", "type": "class", "start": "08:00", "end": "08:45" }
              ]
            }
          },
          "subjects": { "math": { "name": "数学", "color": "#2980B9" } },
          "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "math" } ] } }
        }
        """
    }

    func testEntriesListExistingSchedulesAndDefaultSelection() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)

        let entries = library.entries()
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].id, "schedule.jsonc")
        XCTAssertEqual(entries[0].name, "默认课表")
        XCTAssertEqual(library.activeEntry().id, "schedule.jsonc")
    }

    func testImportCopiesScheduleAndActivationPersists() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)

        let imported = try library.importSchedule(
            sourceName: "别人的课表.jsonc",
            text: scheduleText(name: "别人的课表", semesterStart: "2025-02-24")
        )
        try library.setActive(id: imported.id)

        XCTAssertEqual(imported.id, "schedules/别人的课表.jsonc")
        XCTAssertEqual(imported.name, "别人的课表")
        XCTAssertEqual(imported.semesterStart, "2025-02-24")
        XCTAssertEqual(library.entries().count, 2)
        XCTAssertEqual(library.activeEntry().id, imported.id)
        XCTAssertEqual(try String(contentsOf: library.activeFileURL, encoding: .utf8),
                       "schedules/别人的课表.jsonc\n")

        let duplicate = try library.importSchedule(sourceName: "别人的课表.jsonc",
                                                    text: scheduleText(name: "另一份"))
        XCTAssertEqual(duplicate.id, "schedules/别人的课表 2.jsonc")
    }

    func testInvalidImportIsRejectedWithoutFile() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)

        XCTAssertThrowsError(try library.importSchedule(sourceName: "坏文件.jsonc",
                                                         text: "{ not valid json"))
        XCTAssertEqual(library.entries().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: library.libraryDirectory.appending(path: "坏文件.jsonc").path))
    }

    func testStaleActiveIDFallsBackToFirstEntry() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)
        try Data("schedules/missing.jsonc\n".utf8).write(to: library.activeFileURL)

        XCTAssertEqual(library.activeEntry().id, "schedule.jsonc")
    }

    func testExportAndDeleteSchedule() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)
        let imported = try library.importSchedule(
            sourceName: "旧课表.jsonc",
            text: scheduleText(name: "旧课表")
        )
        try library.setActive(id: imported.id)

        let exported = tempDir.appending(path: "导出.jsonc")
        try library.exportSchedule(id: imported.id, to: exported)
        XCTAssertEqual(try String(contentsOf: exported, encoding: .utf8),
                       scheduleText(name: "旧课表"))

        try library.deleteSchedule(id: imported.id)
        XCTAssertEqual(library.entries().count, 1)
        XCTAssertEqual(library.activeEntry().id, "schedule.jsonc")
        XCTAssertThrowsError(try library.deleteSchedule(id: "schedule.jsonc")) { error in
            XCTAssertEqual(error as? ScheduleLibraryError, .cannotDeleteLastSchedule)
        }
    }

    func testSyncSettingsPathIsPerSchedule() throws {
        let primary = tempDir.appending(path: "schedule.jsonc")
        try ScheduleFileStore(url: primary).save(text: scheduleText(name: "默认课表"))
        let library = ScheduleLibrary(defaultURL: primary)
        let imported = try library.importSchedule(sourceName: "旧课表.jsonc",
                                                   text: scheduleText(name: "旧课表"))

        XCTAssertEqual(library.syncSettingsURL(for: primary),
                       tempDir.appending(path: "sync.jsonc"))
        XCTAssertEqual(library.syncSettingsURL(for: imported.url),
                       tempDir.appending(path: "sync/旧课表.jsonc"))
    }
}
