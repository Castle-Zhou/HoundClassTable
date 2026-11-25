import Foundation
import HoundWeb
import XCTest

final class HTTPResponseTests: XCTestCase {

    func testSerializesStatusHeadersAndBody() throws {
        let response = HTTPResponse.json(Data(#"{"ok":true}"#.utf8))
        let text = String(decoding: response.serialized(forMethod: "GET"), as: UTF8.self)

        XCTAssertTrue(text.hasPrefix("HTTP/1.1 200 OK\r\n"))
        XCTAssertTrue(text.contains("Content-Type: application/json\r\n"))
        XCTAssertTrue(text.contains("Content-Length: 11\r\n"))
        XCTAssertTrue(text.contains("Cache-Control: no-cache\r\n"))
        XCTAssertTrue(text.contains("Connection: close\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\n" + #"{"ok":true}"#))
    }

    func testHEADOmitsBodyButKeepsEntityContentLength() {
        let response = HTTPResponse(status: 200, headers: ["Content-Type": "text/plain"],
                                    body: Data("hello".utf8))
        let text = String(decoding: response.serialized(forMethod: "HEAD"), as: UTF8.self)

        XCTAssertTrue(text.contains("Content-Length: 5\r\n"))
        XCTAssertTrue(text.hasSuffix("\r\n\r\n"))
        XCTAssertFalse(text.contains("hello"))
    }

    func testForcesMandatoryHeaders() {
        let response = HTTPResponse(
            status: 200,
            headers: [
                "Content-Length": "999",
                "Cache-Control": "max-age=60",
                "Connection": "keep-alive",
                "X-Extra": "v",
            ],
            body: Data("abc".utf8)
        )
        let text = String(decoding: response.serialized(forMethod: "GET"), as: UTF8.self)

        XCTAssertTrue(text.contains("Content-Length: 3\r\n"))
        XCTAssertTrue(text.contains("Cache-Control: no-cache\r\n"))
        XCTAssertTrue(text.contains("Connection: close\r\n"))
        XCTAssertTrue(text.contains("X-Extra: v\r\n"))
        XCTAssertFalse(text.contains("999"))
        XCTAssertFalse(text.contains("keep-alive"))
        XCTAssertFalse(text.contains("max-age"))
    }

    func testHelperResponses() {
        XCTAssertEqual(HTTPResponse.notFound().status, 404)
        XCTAssertEqual(HTTPResponse.badRequest().status, 400)
        XCTAssertEqual(HTTPResponse.internalServerError().status, 500)
        XCTAssertEqual(HTTPResponse.serviceUnavailable().status, 503)

        let notAllowed = HTTPResponse.methodNotAllowed()
        XCTAssertEqual(notAllowed.status, 405)
        XCTAssertEqual(notAllowed.header("allow"), "GET, HEAD")

        XCTAssertEqual(HTTPResponse.json("{}").contentType, "application/json")
        XCTAssertEqual(HTTPResponse.html("<p>x</p>").contentType, "text/html; charset=utf-8")
        XCTAssertEqual(HTTPResponse.text("x").contentType, "text/plain; charset=utf-8")
    }

    func testReasonPhrases() {
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 200), "OK")
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 400), "Bad Request")
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 404), "Not Found")
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 405), "Method Not Allowed")
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 500), "Internal Server Error")
        XCTAssertEqual(HTTPResponse.reasonPhrase(for: 503), "Service Unavailable")
    }
}
