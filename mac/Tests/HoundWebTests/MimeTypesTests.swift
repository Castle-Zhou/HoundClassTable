import Foundation
import HoundWeb
import XCTest

final class MimeTypesTests: XCTestCase {

    func testKnownExtensions() {
        let expected: [(String, String)] = [
            ("html", "text/html; charset=utf-8"),
            ("css", "text/css; charset=utf-8"),
            ("js", "text/javascript; charset=utf-8"),
            ("mjs", "text/javascript; charset=utf-8"),
            ("json", "application/json"),
            ("svg", "image/svg+xml"),
            ("png", "image/png"),
            ("jpg", "image/jpeg"),
            ("jpeg", "image/jpeg"),
            ("ico", "image/x-icon"),
            ("map", "application/json"),
            ("woff2", "font/woff2"),
            ("txt", "text/plain; charset=utf-8"),
        ]

        for (ext, contentType) in expected {
            XCTAssertEqual(MimeTypes.contentType(forExtension: ext), contentType, ext)
        }
    }

    func testCaseAndLeadingDotAreIgnored() {
        XCTAssertEqual(MimeTypes.contentType(forExtension: "HTML"), "text/html; charset=utf-8")
        XCTAssertEqual(MimeTypes.contentType(forExtension: ".PNG"), "image/png")
        XCTAssertEqual(MimeTypes.contentType(forExtension: ".jpeg"), "image/jpeg")
    }

    func testUnknownExtensionFallsBackToOctetStream() {
        XCTAssertEqual(MimeTypes.contentType(forExtension: "wasm"), "application/octet-stream")
        XCTAssertEqual(MimeTypes.contentType(forExtension: ""), "application/octet-stream")
        XCTAssertEqual(MimeTypes.contentType(forExtension: "tar.gz"), "application/octet-stream")
    }

    func testURLOverload() {
        XCTAssertEqual(MimeTypes.contentType(for: URL(fileURLWithPath: "/tmp/app.js")),
                       "text/javascript; charset=utf-8")
        XCTAssertEqual(MimeTypes.contentType(for: URL(fileURLWithPath: "/tmp/readme")),
                       "application/octet-stream")
    }
}
