import Foundation
import HoundWeb
import XCTest

final class StaticFileResolverTests: XCTestCase {
    private var baseDir: URL!
    private var root: URL!

    override func setUpWithError() throws {
        baseDir = FileManager.default.temporaryDirectory
            .appending(path: "HoundWebTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        root = baseDir.appending(path: "root", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: root.appending(path: "sub", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )

        try Data("<html>index</html>".utf8).write(to: root.appending(path: "index.html"))
        try Data("console.log(1)".utf8).write(to: root.appending(path: "app.js"))
        try Data("body{}".utf8).write(to: root.appending(path: "sub/site.css"))
        try Data("secret".utf8).write(to: baseDir.appending(path: "secret.txt"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: baseDir)
    }

    func testRootMapsToIndexHTML() throws {
        let resolver = StaticFileResolver(root: root)
        let resolved = try XCTUnwrap(resolver.resolve(path: "/"))

        XCTAssertEqual(resolved.url.lastPathComponent, "index.html")
        XCTAssertEqual(resolved.contentType, "text/html; charset=utf-8")
        XCTAssertEqual(try Data(contentsOf: resolved.url), Data("<html>index</html>".utf8))
    }

    func testServesFileByExtension() throws {
        let resolver = StaticFileResolver(root: root)

        let js = try XCTUnwrap(resolver.resolve(path: "/app.js"))
        XCTAssertEqual(js.url.lastPathComponent, "app.js")
        XCTAssertEqual(js.contentType, "text/javascript; charset=utf-8")

        let css = try XCTUnwrap(resolver.resolve(path: "/sub/site.css"))
        XCTAssertEqual(css.contentType, "text/css; charset=utf-8")

        let read = try XCTUnwrap(resolver.read(path: "/app.js"))
        XCTAssertEqual(read.data, Data("console.log(1)".utf8))
        XCTAssertEqual(read.contentType, "text/javascript; charset=utf-8")
    }

    func testPercentDecodesPath() throws {
        let resolver = StaticFileResolver(root: root)
        let resolved = try XCTUnwrap(resolver.resolve(path: "/sub/%73ite.css"))

        XCTAssertEqual(resolved.url.lastPathComponent, "site.css")
    }

    func testRejectsTraversal() {
        let resolver = StaticFileResolver(root: root)

        XCTAssertNil(resolver.resolve(path: "/../secret.txt"))
        XCTAssertNil(resolver.resolve(path: "/sub/../../secret.txt"))
        XCTAssertNil(resolver.resolve(path: "/%2e%2e/secret.txt"))
        XCTAssertNil(resolver.resolve(path: "/%2e%2e%2fsecret.txt"))
        XCTAssertNil(resolver.resolve(path: "/sub/%2E%2E/%2E%2E/secret.txt"))
    }

    func testRejectsDirectoryPaths() {
        let resolver = StaticFileResolver(root: root)

        XCTAssertNil(resolver.resolve(path: "/sub"))
        XCTAssertNil(resolver.resolve(path: "/sub/"))
    }

    func testRejectsMissingFiles() {
        let resolver = StaticFileResolver(root: root)

        XCTAssertNil(resolver.resolve(path: "/missing.js"))
        XCTAssertNil(resolver.read(path: "/missing.js"))
        XCTAssertNil(resolver.resolve(path: "/sub/missing.css"))
    }

    func testRejectsNilRoot() {
        let resolver = StaticFileResolver(root: nil)

        XCTAssertNil(resolver.resolve(path: "/"))
        XCTAssertNil(resolver.resolve(path: "/index.html"))
    }

    func testRejectsSymlinkEscape() throws {
        let link = root.appending(path: "leak.txt")
        try FileManager.default.createSymbolicLink(
            at: link,
            withDestinationURL: baseDir.appending(path: "secret.txt")
        )

        let resolver = StaticFileResolver(root: root)
        XCTAssertNil(resolver.resolve(path: "/leak.txt"))
    }

    func testStripsQueryString() throws {
        let resolver = StaticFileResolver(root: root)
        let resolved = try XCTUnwrap(resolver.resolve(path: "/app.js?v=2"))

        XCTAssertEqual(resolved.url.lastPathComponent, "app.js")
    }
}
