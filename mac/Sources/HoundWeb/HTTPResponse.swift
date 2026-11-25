import Foundation

/// 一个完整的 HTTP 响应。`serialized(forMethod:)` 负责生成状态行、必备 headers 与 body。
public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var reason: String
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, reason: String? = nil,
                headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.reason = reason ?? HTTPResponse.reasonPhrase(for: status)
        self.headers = headers
        self.body = body
    }

    public var contentType: String? {
        header("Content-Type")
    }

    /// 大小写不敏感地读取 header。
    public func header(_ name: String) -> String? {
        if let exact = headers[name] { return exact }
        return headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// 生成完整响应字节。
    ///
    /// 固定携带 `Content-Type`、`Content-Length`、`Cache-Control: no-cache` 与
    /// `Connection: close`；HEAD 响应省略 body，但 `Content-Length` 仍为实体长度。
    public func serialized(forMethod method: String) -> Data {
        var extras = headers
        let contentType = Self.take("Content-Type", from: &extras)
            ?? "text/plain; charset=utf-8"
        _ = Self.take("Content-Length", from: &extras)
        _ = Self.take("Cache-Control", from: &extras)
        _ = Self.take("Connection", from: &extras)

        var lines = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Cache-Control: no-cache",
            "Connection: close",
        ]
        for key in extras.keys.sorted() {
            lines.append("\(key): \(extras[key] ?? "")")
        }

        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if method.uppercased() != "HEAD" {
            data.append(body)
        }
        return data
    }

    public static func reasonPhrase(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 408: return "Request Timeout"
        case 413: return "Content Too Large"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 503: return "Service Unavailable"
        default: return "Unknown"
        }
    }

    // MARK: - 构造辅助

    public static func text(_ text: String, status: Int = 200,
                            contentType: String = "text/plain; charset=utf-8") -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": contentType],
                     body: Data(text.utf8))
    }

    public static func html(_ html: String, status: Int = 200) -> HTTPResponse {
        text(html, status: status, contentType: "text/html; charset=utf-8")
    }

    public static func json(_ body: Data, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["Content-Type": "application/json"],
                     body: body)
    }

    public static func json(_ text: String, status: Int = 200) -> HTTPResponse {
        json(Data(text.utf8), status: status)
    }

    public static func badRequest(_ message: String = "Bad Request") -> HTTPResponse {
        text(message, status: 400)
    }

    public static func notFound() -> HTTPResponse {
        text("Not Found", status: 404)
    }

    public static func methodNotAllowed(allow: String = "GET, HEAD") -> HTTPResponse {
        HTTPResponse(status: 405, headers: ["Allow": allow],
                     body: Data("Method Not Allowed\n".utf8))
    }

    public static func internalServerError(_ message: String = "Internal Server Error") -> HTTPResponse {
        text(message, status: 500)
    }

    public static func serviceUnavailable(_ message: String = "Service Unavailable") -> HTTPResponse {
        text(message, status: 503)
    }

    private static func take(_ name: String,
                             from headers: inout [String: String]) -> String? {
        guard let key = headers.keys.first(where: {
            $0.caseInsensitiveCompare(name) == .orderedSame
        }) else { return nil }
        return headers.removeValue(forKey: key)
    }
}
