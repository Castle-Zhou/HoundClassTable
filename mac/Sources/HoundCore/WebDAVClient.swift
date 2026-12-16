import Foundation

/// 可替换的 HTTP 传输层，测试里用它模拟 WebDAV 服务器。
public protocol WebDAVTransport: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, URLResponse)
}

public struct URLSessionTransport: WebDAVTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request)
    }
}

/// 只操作单个远端文件的 WebDAV 客户端。
///
/// 不依赖 ETag：远端内容通过 GET 读取后由调用方计算哈希，避免不同服务器
/// 对 HEAD/ETag 的实现差异。PUT、MKCOL 都是幂等操作，可安全重试。
public struct WebDAVClient: Sendable {
    public let server: String
    public let remotePath: String
    public let username: String
    public let password: String
    public let transport: any WebDAVTransport
    public let maxAttempts: Int
    public let retryDelays: [TimeInterval]

    public init(server: String,
                remotePath: String,
                username: String,
                password: String,
                transport: any WebDAVTransport = URLSessionTransport(),
                maxAttempts: Int = 3,
                retryDelays: [TimeInterval] = [0.3, 0.9]) {
        self.server = server
        self.remotePath = remotePath
        self.username = username
        self.password = password
        self.transport = transport
        self.maxAttempts = max(1, maxAttempts)
        self.retryDelays = retryDelays
    }

    /// 远端文件文本；404 返回 nil。
    public func download() async throws -> String? {
        let (data, response) = try await send(method: "GET", url: try remoteURL())
        switch response.statusCode {
        case 200:
            guard let text = String(data: data, encoding: .utf8) else {
                throw SyncError.transport("远端课表不是有效的 UTF-8 文本")
            }
            return text
        case 404:
            return nil
        default:
            throw statusError(response, data: data)
        }
    }

    /// 上传文本；父目录不存在时逐级创建。
    public func upload(_ text: String) async throws {
        try await ensureParentDirectories()
        let (data, response) = try await send(method: "PUT",
                                              url: try remoteURL(),
                                              body: Data(text.utf8),
                                              contentType: "application/jsonc; charset=utf-8")
        switch response.statusCode {
        case 200, 201, 204:
            return
        default:
            throw statusError(response, data: data)
        }
    }

    /// 删除远端文件；不存在（404）视为成功。
    public func delete() async throws {
        let (data, response) = try await send(method: "DELETE", url: try remoteURL())
        switch response.statusCode {
        case 200, 202, 204, 404:
            return
        default:
            throw statusError(response, data: data)
        }
    }

    /// 按 remotePath 的目录层级逐级 MKCOL；已存在（405）视为成功。
    public func ensureParentDirectories() async throws {
        let components = normalizedRemotePath.split(separator: "/").dropLast()
        var prefix: [Substring] = []
        for component in components {
            prefix.append(component)
            let url = try remoteURL(path: prefix.joined(separator: "/"))
            let (data, response) = try await send(method: "MKCOL", url: url)
            switch response.statusCode {
            case 200, 201, 204, 405:
                continue
            case 401, 403:
                throw SyncError.unauthorized
            default:
                throw statusError(response, data: data)
            }
        }
    }

    // MARK: - 请求

    private var normalizedRemotePath: String {
        remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func remoteURL(path: String? = nil) throws -> URL {
        let trimmed = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: trimmed),
              let scheme = base.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              base.host != nil else {
            throw SyncError.invalidServerURL(server)
        }
        let relative = path ?? normalizedRemotePath
        return relative.isEmpty ? base : base.appending(path: relative)
    }

    private func send(method: String, url: URL, body: Data? = nil,
                      contentType: String? = nil) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        let credentials = Data("\(username):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.setValue("HoundClassTable/0.1", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = body
            request.setValue(contentType ?? "application/octet-stream",
                             forHTTPHeaderField: "Content-Type")
        }

        do {
            return try await withRetry {
                let (data, response) = try await transport.perform(request)
                guard let http = response as? HTTPURLResponse else {
                    throw SyncError.transport("非 HTTP 响应")
                }
                // 5xx / 408 / 429 在重试循环内抛出；其余状态由调用方处理。
                if http.statusCode == 408 || http.statusCode == 429
                    || (500 ... 599).contains(http.statusCode) {
                    throw statusError(http, data: data)
                }
                return (data, http)
            }
        } catch let error as URLError {
            throw SyncError.transport(error.localizedDescription)
        }
    }

    private func withRetry<T>(_ operation: () async throws -> T) async throws -> T {
        var lastError: Error?
        for attempt in 0 ..< maxAttempts {
            do {
                return try await operation()
            } catch {
                lastError = error
                guard isRetryable(error), attempt + 1 < maxAttempts else { throw error }
                let delay = retryDelays.isEmpty
                    ? 0
                    : retryDelays[min(attempt, retryDelays.count - 1)]
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
            }
        }
        throw lastError ?? SyncError.transport("未知错误")
    }

    private func isRetryable(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            return urlError.code != .cancelled && urlError.code != .userAuthenticationRequired
        }
        switch error {
        case SyncError.transport:
            return true
        case SyncError.server(let status, _):
            return status == 408 || status == 429 || (500 ... 599).contains(status)
        default:
            return false
        }
    }

    private func statusError(_ response: HTTPURLResponse, data: Data) -> SyncError {
        if response.statusCode == 401 || response.statusCode == 403 {
            return .unauthorized
        }
        var message = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if message.count > 200 {
            message = String(message.prefix(200))
        }
        return .server(status: response.statusCode, message: message)
    }
}
