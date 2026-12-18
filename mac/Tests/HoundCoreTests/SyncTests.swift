import Foundation
import HoundCore
import XCTest

/// 同步冲突算法、配置读写、WebDAV 请求与同步服务。
final class SyncTests: XCTestCase {

    private let scheduleA = """
    {
      "formatVersion": 2,
      "meta": { "name": "课表 A", "semesterStart": "2026-09-01", "defaultTimeLayout": "regular" },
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

    private let scheduleB = """
    {
      "formatVersion": 2,
      "meta": { "name": "课表 B", "semesterStart": "2026-09-01", "defaultTimeLayout": "regular" },
      "timeLayouts": {
        "regular": {
          "name": "常规作息",
          "entries": [
            { "id": "p1", "name": "第1节", "type": "class", "start": "09:00", "end": "09:45" }
          ]
        }
      },
      "subjects": { "physics": { "name": "物理", "color": "#8E44AD" } },
      "grid": { "mon": { "p1": [ { "weeks": "1-16", "subject": "physics" } ] } }
    }
    """

    // MARK: - 纯函数

    func testPlanSyncMatrix() {
        XCTAssertEqual(planSync(localHash: "a", remoteHash: nil, baselineHash: nil), .upload)
        XCTAssertEqual(planSync(localHash: "a", remoteHash: nil, baselineHash: "a"), .upload)
        XCTAssertEqual(planSync(localHash: "a", remoteHash: "a", baselineHash: nil), .noop)
        XCTAssertEqual(planSync(localHash: "a", remoteHash: "b", baselineHash: nil), .conflict)
        XCTAssertEqual(planSync(localHash: "a", remoteHash: "a", baselineHash: "a"), .noop)
        XCTAssertEqual(planSync(localHash: "b", remoteHash: "a", baselineHash: "a"), .upload)
        XCTAssertEqual(planSync(localHash: "a", remoteHash: "b", baselineHash: "a"), .download)
        XCTAssertEqual(planSync(localHash: "b", remoteHash: "c", baselineHash: "a"), .conflict)
        XCTAssertEqual(planSync(localHash: "b", remoteHash: "b", baselineHash: "a"), .noop)
    }

    func testSyncHashMatchesSHA256() {
        XCTAssertEqual(syncHash("hello"),
                       "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }

    // MARK: - 配置

    func testSettingsStoreRoundTripAndComments() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appending(path: "sync.jsonc")
        let store = SyncSettingsStore(url: url)

        XCTAssertEqual(try store.load(), SyncSettings())

        let text = """
        {
          // WebDAV 根地址
          "server": "https://example.com/dav",
          "username": "user",
          "remotePath": "/HoundClassTable/schedule.jsonc",
          "autoSync": false,
          "lastSyncedHash": "abc",
        }
        """
        try Data(text.utf8).write(to: url)

        let loaded = try store.load()
        XCTAssertEqual(loaded.server, "https://example.com/dav")
        XCTAssertFalse(loaded.autoSync)
        XCTAssertEqual(loaded.lastSyncedHash, "abc")

        try store.save(loaded)
        XCTAssertEqual(try store.load(), loaded)
    }

    func testMissingSettingsUseScheduleBasedDefaultRemotePath() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "hound-sync-missing-\(UUID().uuidString).jsonc")
        let settings = try SyncSettingsStore(url: url)
            .load(defaultRemotePath: "/HoundClassTable/旧课表.jsonc")
        XCTAssertEqual(settings.remotePath, "/HoundClassTable/旧课表.jsonc")
    }

    func testSettingsPathResolution() {
        let scheduleURL = URL(fileURLWithPath: "/tmp/hound/schedule.jsonc")
        XCTAssertEqual(defaultSyncSettingsURL(scheduleURL: scheduleURL).path,
                       "/tmp/hound/sync.jsonc")
        let librarySchedule = URL(fileURLWithPath: "/tmp/hound/schedules/旧课表.jsonc")
        XCTAssertEqual(defaultSyncSettingsURL(scheduleURL: librarySchedule).path,
                       "/tmp/hound/sync/旧课表.jsonc")
        XCTAssertEqual(resolveSyncSettingsURL(scheduleURL: scheduleURL,
                                              explicit: "/tmp/other.jsonc").path,
                       "/tmp/other.jsonc")
    }

    // MARK: - 同步服务

    func testUploadWhenRemoteMissing() async throws {
        let context = try makeContext(local: scheduleA, remote: nil)
        let result = try await context.service.sync()

        XCTAssertEqual(result.outcome, .uploaded)
        XCTAssertEqual(context.server.remoteText, scheduleA)
        XCTAssertEqual(try context.settingsStore.load().lastSyncedHash, syncHash(scheduleA))
    }

    func testDeleteRemoteClearsStorageAndBaseline() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleA,
                                      baseline: syncHash(scheduleA))
        try await context.service.deleteRemote()

        XCTAssertNil(context.server.remoteText)
        XCTAssertNil(try context.settingsStore.load().lastSyncedHash)
        XCTAssertTrue(context.server.log.contains { $0.hasPrefix("DELETE ") && $0.hasSuffix("HoundClassTable/schedule.jsonc") })
    }

    func testDownloadWhenRemoteChanged() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleB,
                                      baseline: syncHash(scheduleA))
        let result = try await context.service.sync()

        XCTAssertEqual(result.outcome, .downloaded)
        XCTAssertEqual(try context.scheduleStore.readCurrentText(), scheduleB)
        XCTAssertEqual(try context.settingsStore.load().lastSyncedHash, syncHash(scheduleB))
    }

    func testNoopWhenAlreadyInSync() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleA,
                                      baseline: syncHash(scheduleA))
        let result = try await context.service.sync()

        XCTAssertEqual(result.outcome, .noop)
        XCTAssertEqual(context.server.log.filter { $0.hasPrefix("PUT") }.count, 0)
    }

    func testConflictDoesNotWriteEitherSide() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleB,
                                      baseline: syncHash("old"))

        do {
            _ = try await context.service.sync()
            XCTFail("应抛出冲突")
        } catch {
            XCTAssertEqual(error as? SyncError, .conflict)
        }
        XCTAssertEqual(try context.scheduleStore.readCurrentText(), scheduleA)
        XCTAssertEqual(context.server.remoteText, scheduleB)
    }

    func testForcedUploadOverridesConflict() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleB,
                                      baseline: syncHash("old"))
        let result = try await context.service.sync(force: .upload)

        XCTAssertEqual(result.outcome, .uploaded)
        XCTAssertEqual(context.server.remoteText, scheduleA)
    }

    func testForcedDownloadOverridesConflict() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: scheduleB,
                                      baseline: syncHash("old"))
        let result = try await context.service.sync(force: .download)

        XCTAssertEqual(result.outcome, .downloaded)
        XCTAssertEqual(try context.scheduleStore.readCurrentText(), scheduleB)
    }

    func testInvalidRemoteScheduleKeepsLocalFile() async throws {
        let context = try makeContext(local: scheduleA,
                                      remote: "{ not a schedule }",
                                      baseline: syncHash(scheduleA))

        do {
            _ = try await context.service.sync(force: .download)
            XCTFail("应抛出租解析错误")
        } catch {
            guard case .invalidRemoteSchedule = error as? SyncError else {
                return XCTFail("期望 invalidRemoteSchedule，实际: \(error)")
            }
        }
        XCTAssertEqual(try context.scheduleStore.readCurrentText(), scheduleA)
    }

    func testMissingPasswordFailsWithoutRequests() async throws {
        unsetenv("HOUNDCLASSTABLE_WEBDAV_PASSWORD")
        let context = try makeContext(local: scheduleA, remote: nil, password: nil)

        do {
            _ = try await context.service.sync()
            XCTFail("应抛出缺少密码")
        } catch {
            XCTAssertEqual(error as? SyncError, .missingPassword)
        }
        XCTAssertTrue(context.server.log.isEmpty)
    }

    // MARK: - WebDAV 客户端

    func testClientCreatesParentDirectoriesAndSendsBasicAuth() async throws {
        let server = FakeWebDAVServer(remote: nil)
        let client = WebDAVClient(server: "https://example.com/dav",
                                  remotePath: "HoundClassTable/schedule.jsonc",
                                  username: "user",
                                  password: "secret",
                                  transport: server,
                                  maxAttempts: 1,
                                  retryDelays: [])

        try await client.upload(scheduleA)

        XCTAssertEqual(server.log, [
            "MKCOL /dav/HoundClassTable",
            "PUT /dav/HoundClassTable/schedule.jsonc",
        ])
        XCTAssertEqual(server.lastAuthorization, "Basic dXNlcjpzZWNyZXQ=")
        XCTAssertEqual(server.remoteText, scheduleA)
    }

    func testClientReturnsNilForMissingRemote() async throws {
        let server = FakeWebDAVServer(remote: nil)
        let client = WebDAVClient(server: "https://example.com/dav",
                                  remotePath: "schedule.jsonc",
                                  username: "user",
                                  password: "secret",
                                  transport: server,
                                  maxAttempts: 1,
                                  retryDelays: [])
        let text = try await client.download()
        XCTAssertNil(text)
    }

    func testClientRetriesServerErrors() async throws {
        let server = FakeWebDAVServer(remote: nil, failures: [500, 503])
        let client = WebDAVClient(server: "https://example.com/dav",
                                  remotePath: "schedule.jsonc",
                                  username: "user",
                                  password: "secret",
                                  transport: server,
                                  maxAttempts: 3,
                                  retryDelays: [])
        try await client.upload(scheduleA)

        XCTAssertEqual(server.log.filter { $0.hasPrefix("PUT") }.count, 3)
        XCTAssertEqual(server.remoteText, scheduleA)
    }

    // MARK: - 辅助

    private struct Context {
        let scheduleStore: ScheduleFileStore
        let settingsStore: SyncSettingsStore
        let service: ScheduleSyncService
        let server: FakeWebDAVServer
    }

    private func makeContext(local: String,
                             remote: String?,
                             baseline: String? = nil,
                             password: String? = "secret") throws -> Context {
        let directory = try makeTemporaryDirectory()
        let scheduleURL = directory.appending(path: "schedule.jsonc")
        try Data(local.utf8).write(to: scheduleURL)

        let settings = SyncSettings(server: "https://example.com/dav",
                                    username: "user",
                                    remotePath: "/HoundClassTable/schedule.jsonc",
                                    autoSync: false,
                                    lastSyncedHash: baseline)
        let settingsURL = directory.appending(path: "sync.jsonc")
        try SyncSettingsStore(url: settingsURL).save(settings)

        let passwordStore = MemoryPasswordStore(password: password)
        let server = FakeWebDAVServer(remote: remote)
        let settingsStore = SyncSettingsStore(url: settingsURL)
        let service = ScheduleSyncService(
            scheduleStore: ScheduleFileStore(url: scheduleURL),
            settingsStore: settingsStore,
            passwordStore: passwordStore,
            transport: server
        )
        return Context(scheduleStore: ScheduleFileStore(url: scheduleURL),
                       settingsStore: settingsStore,
                       service: service,
                       server: server)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "hound-sync-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

// MARK: - 测试替身

private final class MemoryPasswordStore: SyncPasswordStore, @unchecked Sendable {
    private let password: String?

    init(password: String?) {
        self.password = password
    }

    func password(server: String, username: String) throws -> String? {
        password
    }

    func setPassword(_ password: String?, server: String, username: String) throws {}
}

private final class FakeWebDAVServer: WebDAVTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: String?
    private var failures: [Int]
    private var requests: [String] = []
    private var authorization: String?

    init(remote: String?, failures: [Int] = []) {
        storage = remote
        self.failures = failures
    }

    var remoteText: String? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var log: [String] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    var lastAuthorization: String? {
        lock.lock()
        defer { lock.unlock() }
        return authorization
    }

    func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try lockedPerform(request)
    }

    private func lockedPerform(_ request: URLRequest) throws -> (Data, URLResponse) {
        lock.lock()
        defer { lock.unlock() }

        guard let url = request.url else {
            throw URLError(.badURL)
        }
        let method = request.httpMethod ?? ""
        requests.append("\(method) \(url.path)")
        authorization = request.value(forHTTPHeaderField: "Authorization")

        if !failures.isEmpty {
            let status = failures.removeFirst()
            return (Data("failed".utf8), response(status, url: url))
        }

        switch method {
        case "GET":
            if let storage {
                return (Data(storage.utf8), response(200, url: url))
            }
            return (Data(), response(404, url: url))
        case "PUT":
            storage = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
            return (Data(), response(201, url: url))
        case "MKCOL":
            return (Data(), response(405, url: url))
        case "DELETE":
            storage = nil
            return (Data(), response(204, url: url))
        default:
            return (Data(), response(405, url: url))
        }
    }

    private func response(_ status: Int, url: URL) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                        headerFields: nil)!
    }
}
