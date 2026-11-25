import Foundation
import HoundWeb
import XCTest

final class HTTPRequestTests: XCTestCase {

    func testParsesSimpleGET() throws {
        let raw = "GET /api/health HTTP/1.1\r\nHost: 127.0.0.1:8787\r\nUser-Agent: XCTest\r\n\r\n"
        let request = try XCTUnwrap(HTTPRequest(headerBlock: raw))

        XCTAssertEqual(request.method, "GET")
        XCTAssertEqual(request.path, "/api/health")
        XCTAssertTrue(request.query.isEmpty)
        XCTAssertEqual(request.headers["host"], "127.0.0.1:8787")
        XCTAssertEqual(request.headers["user-agent"], "XCTest")
        XCTAssertEqual(request.header("User-Agent"), "XCTest")
        XCTAssertEqual(request.header("HOST"), "127.0.0.1:8787")
    }

    func testParsesHEADAndKeepsPathPercentEncoded() throws {
        let request = try XCTUnwrap(
            HTTPRequest(headerBlock: "HEAD /app%20bundle.js HTTP/1.0\r\n\r\n")
        )

        XCTAssertEqual(request.method, "HEAD")
        XCTAssertEqual(request.path, "/app%20bundle.js")
        XCTAssertTrue(request.query.isEmpty)
    }

    func testParsesAndDecodesQuery() throws {
        let raw = "GET /api/now?at=2025-09-01T10%3A20%3A00%2B08%3A00"
            + "&label=%E8%AF%BE%E8%A1%A8&plus=a+b&empty=&flag HTTP/1.1\r\n\r\n"
        let request = try XCTUnwrap(HTTPRequest(headerBlock: raw))

        XCTAssertEqual(request.path, "/api/now")
        XCTAssertEqual(request.query["at"], "2025-09-01T10:20:00+08:00")
        XCTAssertEqual(request.query["label"], "课表")
        XCTAssertEqual(request.query["plus"], "a+b", "查询串只做 percent-decoding，不把 + 当空格")
        XCTAssertEqual(request.query["empty"], "")
        XCTAssertEqual(request.query["flag"], "")
    }

    func testCombinesDuplicateHeaders() throws {
        let raw = "GET / HTTP/1.1\r\nX-Test: one\r\nx-test: two\r\n\r\n"
        let request = try XCTUnwrap(HTTPRequest(headerBlock: raw))

        XCTAssertEqual(request.headers["x-test"], "one, two")
        XCTAssertEqual(request.header("X-TEST"), "one, two")
    }

    func testAcceptsLFOnlyHeaderBlock() throws {
        let request = try XCTUnwrap(HTTPRequest(headerBlock: "GET /api/health HTTP/1.1\nHost: x\n\n"))

        XCTAssertEqual(request.path, "/api/health")
        XCTAssertEqual(request.header("host"), "x")
    }

    func testRejectsMalformedRequestLines() {
        let malformed = [
            "",
            "GET\r\n\r\n",
            "GET / HTTP/1.1 extra\r\n\r\n",
            "GET api/health HTTP/1.1\r\n\r\n",
            "GE(T /api/health HTTP/1.1\r\n\r\n",
            "GET /api/health HTTP/1\r\n\r\n",
            "GET /api/health HTTP/1.1\r\nBadHeader\r\n\r\n",
            "GET /api/health HTTP/1.1\r\nBad Header: value\r\n\r\n",
        ]

        for raw in malformed {
            XCTAssertNil(HTTPRequest(headerBlock: raw), "应拒绝请求头: \(raw.debugDescription)")
        }
    }

    func testRejectsNonUTF8HeaderBlock() {
        let bytes = Data([0x47, 0x45, 0x54, 0x20, 0x2F, 0x20, 0xFF, 0x0D, 0x0A, 0x0D, 0x0A])

        XCTAssertNil(HTTPRequest(headerBlock: bytes))
    }
}
