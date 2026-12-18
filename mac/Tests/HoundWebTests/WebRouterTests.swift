import Foundation
import HoundWeb
import XCTest

final class WebRouterTests: XCTestCase {
    private let scheduleData = Data(#"{"formatVersion":2,"meta":{"name":"test"}}"#.utf8)
    private let nowData = Data(#"{"week":1,"current":null,"currentBreak":null,"next":null}"#.utf8)

    private func request(_ method: String, _ target: String) -> HTTPRequest {
        let raw = "\(method) \(target) HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        return HTTPRequest(headerBlock: raw)!
    }

    @MainActor
    private func makeRouter(schedule: Data? = nil,
                            now: Data? = nil,
                            schedules: Data? = nil) -> (WebRouter, MockWebDataSource) {
        let source = MockWebDataSource(schedule: schedule, now: now)
        source.schedules = schedules
        let router = WebRouter(dataSource: source,
                               staticFiles: StaticFileResolver(root: nil))
        return (router, source)
    }

    @MainActor
    private func makeRouterWithDictionary(scheduleByID: [String: Data])
        -> (WebRouter, MockWebDataSource) {
        let source = MockWebDataSource()
        source.scheduleByID = scheduleByID
        let router = WebRouter(dataSource: source,
                               staticFiles: StaticFileResolver(root: nil))
        return (router, source)
    }

    // MARK: - /api/schedules /api/schedule

    @MainActor
    func testSchedulesReturnsDataSourceJSON() {
        let listData = Data(#"[{"id":"schedule.jsonc","name":"主课表","active":true}]"#.utf8)
        let (router, _) = makeRouter(schedule: scheduleData, schedules: listData)
        let response = router.respond(to: request("GET", "/api/schedules"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.contentType, "application/json")
        XCTAssertEqual(response.body, listData)
    }

    @MainActor
    func testSchedulesUnavailableReturns503() {
        let (router, _) = makeRouter(schedule: scheduleData)
        let response = router.respond(to: request("GET", "/api/schedules"))

        XCTAssertEqual(response.status, 503)
    }

    @MainActor
    func testScheduleByIDReturnsSpecificSchedule() {
        let other = Data(#"{"formatVersion":2,"meta":{"name":"另一份"}}"#.utf8)
        let (router, source) = makeRouterWithDictionary(scheduleByID: ["old.jsonc": other])
        let response = router.respond(
            to: request("GET", "/api/schedule?id=old.jsonc")
        )

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, other)
        XCTAssertEqual(source.requestedScheduleIDs, ["old.jsonc"])
    }

    @MainActor
    func testUnknownScheduleIDReturns404() {
        let (router, _) = makeRouterWithDictionary(scheduleByID: ["old.jsonc": scheduleData])
        let response = router.respond(to: request("GET", "/api/schedule?id=missing.jsonc"))

        XCTAssertEqual(response.status, 404)
    }

    @MainActor
    func testScheduleReturnsDataSourceJSON() {
        let (router, _) = makeRouter(schedule: scheduleData)
        let response = router.respond(to: request("GET", "/api/schedule"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.contentType, "application/json")
        XCTAssertEqual(response.body, scheduleData)
    }

    @MainActor
    func testScheduleUnavailableReturns503() {
        let (router, _) = makeRouter(schedule: nil)
        let response = router.respond(to: request("GET", "/api/schedule"))

        XCTAssertEqual(response.status, 503)
    }

    @MainActor
    func testHEADScheduleKeepsBodyForSerialization() {
        let (router, _) = makeRouter(schedule: scheduleData)
        let response = router.respond(to: request("HEAD", "/api/schedule"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.body, scheduleData)

        let wire = String(decoding: response.serialized(forMethod: "HEAD"), as: UTF8.self)
        XCTAssertTrue(wire.contains("Content-Length: \(scheduleData.count)\r\n"))
        XCTAssertTrue(wire.hasSuffix("\r\n\r\n"), "HEAD 不应发送 body")
    }

    // MARK: - /api/now

    @MainActor
    func testNowWithoutAtPassesNil() {
        let (router, source) = makeRouter(now: nowData)
        let response = router.respond(to: request("GET", "/api/now"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.contentType, "application/json")
        XCTAssertEqual(response.body, nowData)
        XCTAssertEqual(source.requestedInstants.count, 1)
        XCTAssertNil(source.requestedInstants[0])
    }

    @MainActor
    func testNowParsesPercentEncodedISO8601WithOffset() throws {
        let (router, source) = makeRouter(now: nowData)
        let response = router.respond(
            to: request("GET", "/api/now?at=2025-09-01T10%3A20%3A00%2B08%3A00")
        )

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(source.requestedInstants.count, 1)

        let instant = try XCTUnwrap(source.requestedInstants[0])
        XCTAssertEqual(instant.year, 2025)
        XCTAssertEqual(instant.month, 9)
        XCTAssertEqual(instant.day, 1)
        XCTAssertEqual(instant.hour, 10)
        XCTAssertEqual(instant.minute, 20)
    }

    @MainActor
    func testNowAcceptsRawPlusInQuery() throws {
        let (router, source) = makeRouter(now: nowData)
        let response = router.respond(
            to: request("GET", "/api/now?at=2025-09-01T10:20:00+08:00")
        )

        XCTAssertEqual(response.status, 200)
        let instant = try XCTUnwrap(source.requestedInstants[0])
        XCTAssertEqual(instant.year, 2025)
        XCTAssertEqual(instant.month, 9)
        XCTAssertEqual(instant.day, 1)
        XCTAssertEqual(instant.hour, 10)
        XCTAssertEqual(instant.minute, 20)
    }

    @MainActor
    func testNowAcceptsFractionalSeconds() throws {
        let (router, source) = makeRouter(now: nowData)
        let response = router.respond(
            to: request("GET", "/api/now?at=2025-09-01T10%3A20%3A00.250Z")
        )

        XCTAssertEqual(response.status, 200)
        let instant = try XCTUnwrap(source.requestedInstants[0])
        XCTAssertEqual(instant.year, 2025)
        XCTAssertEqual(instant.month, 9)
        XCTAssertEqual(instant.day, 1)
        XCTAssertEqual(instant.hour, 10)
        XCTAssertEqual(instant.minute, 20)
    }

    @MainActor
    func testNowRejectsInvalidAt() {
        let invalid = [
            "not-a-date",
            "2025-09-01T10:20:00",
            "2025-09-01",
            "",
        ]

        for raw in invalid {
            let (router, source) = makeRouter(now: nowData)
            let encoded = raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? raw
            let response = router.respond(to: request("GET", "/api/now?at=\(encoded)"))

            XCTAssertEqual(response.status, 400, "at=\(raw.debugDescription)")
            XCTAssertTrue(source.requestedInstants.isEmpty,
                          "非法 at 不应调用数据源: \(raw.debugDescription)")
        }
    }

    @MainActor
    func testNowUnavailableReturns503() {
        let (router, source) = makeRouter(now: nil)
        let response = router.respond(to: request("GET", "/api/now"))

        XCTAssertEqual(response.status, 503)
        XCTAssertEqual(source.requestedInstants.count, 1)
    }

    @MainActor
    func testNowDataSourceErrorReturns500() {
        let (router, source) = makeRouter(now: nowData)
        source.nowError = MockWebDataError()
        let response = router.respond(to: request("GET", "/api/now"))

        XCTAssertEqual(response.status, 500)
    }

    // MARK: - health / 方法 / 404

    @MainActor
    func testHealthReturnsOK() {
        let (router, source) = makeRouter()
        let response = router.respond(to: request("GET", "/api/health"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.contentType, "application/json")
        XCTAssertEqual(String(decoding: response.body, as: UTF8.self), #"{"status":"ok"}"#)
        XCTAssertTrue(source.requestedInstants.isEmpty)
    }

    @MainActor
    func testNonGetOrHEADReturns405() {
        let (router, _) = makeRouter(schedule: scheduleData, now: nowData)

        for method in ["POST", "PUT", "DELETE", "PATCH"] {
            let response = router.respond(to: request(method, "/api/schedule"))
            XCTAssertEqual(response.status, 405, method)
            XCTAssertEqual(response.header("Allow"), "GET, HEAD", method)
        }

        XCTAssertEqual(router.respond(to: request("POST", "/app.js")).status, 405)
    }

    @MainActor
    func testUnknownAPIPathReturns404() {
        let (router, _) = makeRouter(schedule: scheduleData)
        let response = router.respond(to: request("GET", "/api/unknown"))

        XCTAssertEqual(response.status, 404)
    }

    // MARK: - 静态文件

    @MainActor
    func testServesStaticFile() throws {
        let root = try makeTemporaryWebRoot(files: ["app.js": "console.log(1)"])
        defer { try? FileManager.default.removeItem(at: root) }

        let source = MockWebDataSource()
        let router = WebRouter(dataSource: source,
                               staticFiles: StaticFileResolver(root: root))
        let response = router.respond(to: request("GET", "/app.js"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.contentType, "text/javascript; charset=utf-8")
        XCTAssertEqual(String(decoding: response.body, as: UTF8.self), "console.log(1)")
    }

    @MainActor
    func testMissingStaticPathReturns404() throws {
        let root = try makeTemporaryWebRoot(files: [:])
        defer { try? FileManager.default.removeItem(at: root) }

        let router = WebRouter(dataSource: MockWebDataSource(),
                               staticFiles: StaticFileResolver(root: root))
        let response = router.respond(to: request("GET", "/missing.html"))

        XCTAssertEqual(response.status, 404)
    }

    @MainActor
    private func makeTemporaryWebRoot(files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "HoundWebRouter-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (name, contents) in files {
            try Data(contents.utf8).write(to: root.appending(path: name))
        }
        return root
    }
}
