import Foundation

/// 解析后的 HTTP 请求头（请求行 + headers），不包含 body。
///
/// `path` 保留请求目标中的 percent-encoding 形式，`query` 的 key 与 value 已解码；
/// 查询串中的 `+` 不做 form 语义转换，仍是字面加号。
public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var path: String
    public var query: [String: String]
    /// header 名统一为小写，重复出现的 header 以 ", " 合并。
    public var headers: [String: String]

    public init(method: String, path: String, query: [String: String] = [:],
                headers: [String: String] = [:]) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
    }

    /// 解析以空行结束的请求头字节块；请求行或 header 行非法时返回 nil。
    public init?(headerBlock: Data) {
        guard let text = String(data: headerBlock, encoding: .utf8) else { return nil }
        self.init(headerBlock: text)
    }

    /// 解析以空行结束的请求头文本；请求行或 header 行非法时返回 nil。
    public init?(headerBlock: String) {
        // Swift 把 CRLF 当作单个 Character，先归一化再按 LF 切行。
        let normalized = headerBlock.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        guard let requestLine = lines.first, !requestLine.isEmpty else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }

        let method = String(parts[0])
        let target = String(parts[1])
        let version = String(parts[2])
        guard Self.isToken(method),
              Self.isHTTPVersion(version),
              target.hasPrefix("/") else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { return nil }

            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            guard Self.isToken(name) else { return nil }

            let key = name.lowercased()
            if let existing = headers[key] {
                headers[key] = existing + ", " + value
            } else {
                headers[key] = value
            }
        }

        let pathPart: String
        let queryPart: String?
        if let question = target.firstIndex(of: "?") {
            pathPart = String(target[..<question])
            queryPart = String(target[target.index(after: question)...])
        } else {
            pathPart = target
            queryPart = nil
        }

        self.init(method: method, path: pathPart,
                  query: Self.parseQuery(queryPart), headers: headers)
    }

    /// 大小写不敏感地读取 header。
    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    private static func parseQuery(_ text: String?) -> [String: String] {
        guard let text, !text.isEmpty else { return [:] }

        var result: [String: String] = [:]
        for pair in text.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1,
                                   omittingEmptySubsequences: false)
            let key = percentDecoded(String(parts[0]))
            guard !key.isEmpty else { continue }
            let value = parts.count == 2 ? percentDecoded(String(parts[1])) : ""
            result[key] = value
        }
        return result
    }

    /// RFC 9110 的 token 字符集。
    private static func isToken(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        return text.utf8.allSatisfy { byte in
            switch byte {
            case 0x21, 0x23 ... 0x27, 0x2A, 0x2B, 0x2D, 0x2E,
                 0x30 ... 0x39, 0x41 ... 0x5A, 0x5E ... 0x7A, 0x7C, 0x7E:
                return true
            default:
                return false
            }
        }
    }

    private static func isHTTPVersion(_ text: String) -> Bool {
        guard text.hasPrefix("HTTP/") else { return false }
        let numbers = text.dropFirst("HTTP/".count)
            .split(separator: ".", omittingEmptySubsequences: false)
        return numbers.count == 2 && numbers.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }
}
