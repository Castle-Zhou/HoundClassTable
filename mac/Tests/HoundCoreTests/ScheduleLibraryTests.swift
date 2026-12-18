import Foundation
import HoundCore
import XCTest

/// 多课表库：统一 schedules 目录、激活记录、同步配置路径与旧布局迁移。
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

    private func writeSchedule(_ library: ScheduleLibrary,
                               fileName: String,
                               text: String) throws {
        try FileManager.default.createDirectory(at: library.schedulesDirectory,
                                                withIntermediateDirectories: true)
        try ScheduleFileStore(url: library.schedulesDirectory.appending(path: fileName)).save(text: text)
    }

    func testEntriesListSchedulesAndFirstIsFallbackActive() throws {
        let library = ScheduleLibrary(root: tempDir)
        try writeSchedule(library, fileName: "b.jsonc", text: scheduleText(name: "课表 B"))
        try writeSchedule(library, fileName: "a.jsonc", text: scheduleText(name: "课表 A"))

        let entries = library.entries()
        XCTAssertEqual(entries.map(\.id), ["a.jsonc", "b.jsonc"])
        XCTAssertEqual(entries[0].name, "课表 A")
        XCTAssertEqual(library.activeEntry().id, "a.jsonc")
    }

    func testImportCopiesScheduleAndActivationPersists() throws {
        let library = ScheduleLibrary(root: tempDir)
        try writeSchedule(library, fileName: "schedule.jsonc", text: scheduleText(name: "默认课表"))
        try library.setActive(id: "schedule.jsonc")

        let imported = try library.importSchedule(
            sourceName: "别人的课表.jsonc",
            text: scheduleText(name: "别人的课表", semesterStart: "2025-02-24")
        )
        try library.setActive(id: imported.id)

        XCTAssertEqual(imported.id, "别人的课表.jsonc")
        XCTAssertEqual(imported.name, "别人的课表")
        XCTAssertEqual(imported.semesterStart, "2025-02-24")
        XCTAssertEqual(library.entries().count, 2)
        XCTAssertEqual(library.activeEntry().id, imported.id)
        XCTAssertEqual(try String(contentsOf: library.activeFileURL, encoding: .utf8),
                       "别人的课表.jsonc\n")

        let duplicate = try library.importSchedule(sourceName: "别人的课表.jsonc",
                                                    text: scheduleText(name: "另一份"))
        XCTAssertEqual(duplicate.id, "别人的课表 2.jsonc")
    }

    func testInvalidImportIsRejectedWithoutFile() throws {
        let library = ScheduleLibrary(root: tempDir)
        try writeSchedule(library, fileName: "schedule.jsonc", text: scheduleText(name: "默认课表"))

        XCTAssertThrowsError(try library.importSchedule(sourceName: "坏文件.jsonc",
                                                         text: "{ not valid json"))
        XCTAssertEqual(library.entries().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: library.schedulesDirectory.appending(path: "坏文件.jsonc").path))
    }

    func testStaleActiveIDFallsBackToFirstEntry() throws {
        let library = ScheduleLibrary(root: tempDir)
        try writeSchedule(library, fileName: "schedule.jsonc", text: scheduleText(name: "默认课表"))
        try Data("missing.jsonc\n".utf8).write(to: library.activeFileURL)

        XCTAssertEqual(library.activeEntry().id, "schedule.jsonc")
    }

    func testExportAndDeleteSchedule() throws {
        let library = ScheduleLibrary(root: tempDir)
        try writeSchedule(library, fileName: "schedule.jsonc", text: scheduleText(name: "默认课表"))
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

    func testSyncSettingsPathIsPerScheduleFile() {
        let library = ScheduleLibrary(root: tempDir)
        let scheduleURL = library.schedulesDirectory.appending(path: "旧课表.jsonc")
        XCTAssertEqual(library.syncSettingsURL(for: scheduleURL),
                       tempDir.appending(path: "sync/旧课表.jsonc"))
        XCTAssertEqual(defaultRemotePath(forScheduleURL: scheduleURL),
                       "/HoundClassTable/旧课表.jsonc")
    }

    func testLegacyLayoutMigrationPreservesFilesAndActiveSchedule() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: tempDir.appending(path: "schedules"),
                                        withIntermediateDirectories: true)
        try fileManager.createDirectory(at: tempDir.appending(path: "sync"),
                                        withIntermediateDirectories: true)
        try Data(scheduleText(name: "主课表").utf8)
            .write(to: tempDir.appending(path: "schedule.jsonc"))
        try Data("""
        {"server":"https://example.com","username":"u","remotePath":"/HoundClassTable/schedule.jsonc"}
        """.utf8).write(to: tempDir.appending(path: "sync.jsonc"))
        try Data(scheduleText(name: "旧课表").utf8)
            .write(to: tempDir.appending(path: "schedules/旧课表.jsonc"))
        try Data("schedules/旧课表.jsonc\n".utf8)
            .write(to: tempDir.appending(path: "active-schedule.txt"))

        let library = ScheduleLibrary(root: tempDir)
        try library.migrateLegacyLayout()

        XCTAssertFalse(fileManager.fileExists(atPath: tempDir.appending(path: "schedule.jsonc").path))
        XCTAssertFalse(fileManager.fileExists(atPath: tempDir.appending(path: "sync.jsonc").path))
        XCTAssertTrue(fileManager.fileExists(atPath: library.schedulesDirectory.appending(path: "schedule.jsonc").path))
        XCTAssertTrue(fileManager.fileExists(atPath: library.syncDirectory.appending(path: "schedule.jsonc").path))
        XCTAssertEqual(try String(contentsOf: library.activeFileURL, encoding: .utf8),
                       "旧课表.jsonc\n")
        XCTAssertEqual(library.activeEntry().id, "旧课表.jsonc")
        XCTAssertEqual(Set(library.entries().map(\.id)), ["schedule.jsonc", "旧课表.jsonc"])

        try library.migrateLegacyLayout()
        XCTAssertEqual(library.entries().count, 2)
    }
}
