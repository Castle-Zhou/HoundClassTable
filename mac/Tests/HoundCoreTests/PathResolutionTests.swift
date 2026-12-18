import Foundation
import HoundCore
import XCTest

/// 课表文件路径解析：显式参数 > 环境变量 > 平台默认。
final class PathResolutionTests: XCTestCase {

    private let envKey = "HOUNDCLASSTABLE_FILE"

    override func tearDown() {
        unsetenv(envKey)
        super.tearDown()
    }

    func testExplicitPathWinsOverEnvironment() {
        setenv(envKey, "/tmp/from-env.jsonc", 1)
        XCTAssertEqual(resolveScheduleURL(explicit: "/tmp/explicit.jsonc").path,
                       "/tmp/explicit.jsonc")
    }

    func testEnvironmentOverridesDefault() {
        setenv(envKey, "/tmp/from-env.jsonc", 1)
        XCTAssertEqual(resolveScheduleURL().path, "/tmp/from-env.jsonc")
    }

    func testDefaultPathIsApplicationSupport() {
        unsetenv(envKey)
        let root = defaultLibraryRootURL().path
        XCTAssertTrue(root.hasSuffix("Library/Application Support/HoundClassTable"),
                      "实际根目录: \(root)")
        let path = resolveScheduleURL().path
        XCTAssertTrue(path == root + "/schedule.jsonc" || path.hasPrefix(root + "/schedules/"),
                      "实际路径: \(path)")
    }
}
