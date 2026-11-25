import Foundation
import HoundCore
import XCTest

/// 文件存储：临时目录内的保存/读取与外部改写后的冲突检测。
final class ScheduleFileStoreTests: XCTestCase {

    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appending(path: "HoundClassTableTests-\(UUID().uuidString)",
                       directoryHint: .isDirectory)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private let firstText = """
    {
      "formatVersion": 2,
      "meta": {
        "name": "文件存储测试",
        "semesterStart": "2025-09-01",
        "defaultTimeLayout": "regular"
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
        "mon": {
          "p1": [ { "weeks": "1-20", "subject": "math" } ]
        }
      }
    }
    """

    func testMissingFileReadsNilAndLoadThrows() throws {
        let url = tempDir.appending(path: "schedule.jsonc")
        let store = ScheduleFileStore(url: url)

        XCTAssertNil(try store.readCurrentText())
        XCTAssertThrowsError(try store.load()) { error in
            XCTAssertEqual(error as? ScheduleFileError, .fileNotFound(url: url))
        }
    }

    func testSaveThenLoadRoundTrip() throws {
        // 父目录不存在时保存应自动创建
        let url = tempDir.appending(path: "nested/schedule.jsonc")
        let store = ScheduleFileStore(url: url)

        try store.save(text: firstText)

        let loaded = try store.load()
        XCTAssertEqual(loaded.text, firstText)
        XCTAssertEqual(loaded.schedule, try parseSchedule(jsonc: firstText))
        XCTAssertEqual(try store.readCurrentText(), firstText)
    }

    func testReadCurrentTextSeesExternalModification() throws {
        let url = tempDir.appending(path: "schedule.jsonc")
        let store = ScheduleFileStore(url: url)
        try store.save(text: firstText)
        XCTAssertEqual(try store.readCurrentText(), firstText)

        let secondText = firstText.replacingOccurrences(of: "文件存储测试", with: "外部改写")
        try Data(secondText.utf8).write(to: url, options: .atomic)

        XCTAssertEqual(try store.readCurrentText(), secondText,
                       "readCurrentText 应反映磁盘上的最新内容")
        let loaded = try store.load()
        XCTAssertEqual(loaded.text, secondText)
        XCTAssertEqual(loaded.schedule.meta.name, "外部改写")
    }
}
