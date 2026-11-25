import Foundation
import HoundWeb
import XCTest

final class WebServerTests: XCTestCase {

    @MainActor
    func testServerServesHealthOnLoopback() async throws {
        let source = MockWebDataSource(schedule: Data(#"{"formatVersion":2}"#.utf8))
        let server = WebServer(port: 0, webRoot: nil, dataSource: source)
        var states: [WebServerState] = []
        server.onStateChange = { states.append($0) }
        server.start()
        defer { server.stop() }

        let runningPort = await waitForRunning(server)
        let port = try XCTUnwrap(runningPort, "服务未能启动: \(server.state)")
        XCTAssertTrue(states.contains(.starting))
        XCTAssertTrue(states.contains(.running(port: port)))

        let (data, response) = try await get(port: port, path: "/api/health")
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.statusCode, 200)
        XCTAssertEqual(http.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(http.value(forHTTPHeaderField: "Cache-Control"), "no-cache")
        XCTAssertEqual(http.value(forHTTPHeaderField: "Connection"), "close")
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"status":"ok"}"#)

        server.stop()
        XCTAssertEqual(server.state, .idle)
    }

    @MainActor
    func testServerServesStaticFilesAndHEAD() async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "HoundWebServer-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("<html>ok</html>".utf8).write(to: root.appending(path: "index.html"))
        try Data("console.log(1)".utf8).write(to: root.appending(path: "app.js"))

        let server = WebServer(port: 0, webRoot: root, dataSource: MockWebDataSource())
        server.start()
        defer { server.stop() }
        let runningPort = await waitForRunning(server)
        let port = try XCTUnwrap(runningPort, "服务未能启动: \(server.state)")

        let (indexData, indexResponse) = try await get(port: port, path: "/")
        let indexHTTP = try XCTUnwrap(indexResponse as? HTTPURLResponse)
        XCTAssertEqual(indexHTTP.statusCode, 200)
        XCTAssertEqual(indexHTTP.value(forHTTPHeaderField: "Content-Type"),
                       "text/html; charset=utf-8")
        XCTAssertEqual(String(decoding: indexData, as: UTF8.self), "<html>ok</html>")

        let (jsData, jsResponse) = try await get(port: port, path: "/app.js")
        let jsHTTP = try XCTUnwrap(jsResponse as? HTTPURLResponse)
        XCTAssertEqual(jsHTTP.statusCode, 200)
        XCTAssertEqual(jsHTTP.value(forHTTPHeaderField: "Content-Type"),
                       "text/javascript; charset=utf-8")
        XCTAssertEqual(String(decoding: jsData, as: UTF8.self), "console.log(1)")

        let bodyLength = "<html>ok</html>".utf8.count
        let (headData, headResponse) = try await get(port: port, path: "/", method: "HEAD")
        let headHTTP = try XCTUnwrap(headResponse as? HTTPURLResponse)
        XCTAssertEqual(headHTTP.statusCode, 200)
        XCTAssertEqual(headData.count, 0, "HEAD 不应有 body")
        XCTAssertEqual(headHTTP.value(forHTTPHeaderField: "Content-Length"),
                       String(bodyLength))

        let (_, missingResponse) = try await get(port: port, path: "/missing.js")
        XCTAssertEqual((missingResponse as? HTTPURLResponse)?.statusCode, 404)
    }

    @MainActor
    func testPortConflictReportsFailedState() async throws {
        let first = WebServer(port: 0, webRoot: nil, dataSource: MockWebDataSource())
        first.start()
        defer { first.stop() }
        let firstPort = await waitForRunning(first)
        let port = try XCTUnwrap(firstPort, "第一个服务未能启动: \(first.state)")

        let second = WebServer(port: port, webRoot: nil, dataSource: MockWebDataSource())
        second.start()
        defer { second.stop() }

        let failure = await waitForFailure(second)
        let message = try XCTUnwrap(failure, "端口冲突应进入 failed，实际: \(second.state)")
        XCTAssertFalse(message.isEmpty)
        XCTAssertTrue(first.state.isRunning, "第二个服务失败不应影响第一个服务")
    }

    // MARK: - 辅助

    @MainActor
    private func waitForRunning(_ server: WebServer,
                                timeout: TimeInterval = 5) async -> UInt16? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let port = server.state.runningPort { return port }
            if case .failed = server.state { return nil }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return server.state.runningPort
    }

    @MainActor
    private func waitForFailure(_ server: WebServer,
                                timeout: TimeInterval = 5) async -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if case .failed(let message) = server.state { return message }
            try? await Task.sleep(for: .milliseconds(20))
        }
        if case .failed(let message) = server.state { return message }
        return nil
    }

    @MainActor
    private func get(port: UInt16, path: String,
                     method: String = "GET") async throws -> (Data, URLResponse) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 5
        return try await URLSession.shared.data(for: request)
    }
}
