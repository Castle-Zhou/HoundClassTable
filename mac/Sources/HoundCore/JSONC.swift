import Foundation

public enum JSONCError: Error, Equatable {
    case unterminatedString
    case unterminatedBlockComment
}

/// 去除 JSONC 文本中的 `//` 行注释、`/* */` 块注释（跳过字符串内部）以及尾逗号，
/// 返回可直接交给 `JSONDecoder` 的纯 JSON 字符串。
public func stripJsoncComments(_ text: String) throws -> String {
    let stripped = try stripComments(text)
    return stripTrailingCommas(stripped)
}

private func stripComments(_ text: String) throws -> String {
    let chars = Array(text)
    var out: [Character] = []
    out.reserveCapacity(chars.count)
    var i = 0

    while i < chars.count {
        let c = chars[i]
        if c == "\"" {
            // 字符串原样保留（含转义序列），注释与尾逗号规则不作用于字符串内部
            out.append(c)
            i += 1
            var closed = false
            while i < chars.count {
                let s = chars[i]
                out.append(s)
                i += 1
                if s == "\\", i < chars.count {
                    out.append(chars[i])
                    i += 1
                } else if s == "\"" {
                    closed = true
                    break
                }
            }
            if !closed { throw JSONCError.unterminatedString }
        } else if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
            // 行注释：跳到行尾（保留换行，避免行号错位）
            i += 2
            while i < chars.count, chars[i] != "\n" { i += 1 }
        } else if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
            // 块注释：保留其中的换行
            i += 2
            var closed = false
            while i < chars.count {
                if chars[i] == "*", i + 1 < chars.count, chars[i + 1] == "/" {
                    i += 2
                    closed = true
                    break
                }
                if chars[i] == "\n" { out.append("\n") }
                i += 1
            }
            if !closed { throw JSONCError.unterminatedBlockComment }
        } else {
            out.append(c)
            i += 1
        }
    }
    return String(out)
}

private func stripTrailingCommas(_ text: String) -> String {
    let chars = Array(text)
    var out: [Character] = []
    out.reserveCapacity(chars.count)
    var i = 0

    while i < chars.count {
        let c = chars[i]
        if c == "\"" {
            // 字符串原样保留
            out.append(c)
            i += 1
            while i < chars.count {
                let s = chars[i]
                out.append(s)
                i += 1
                if s == "\\", i < chars.count {
                    out.append(chars[i])
                    i += 1
                } else if s == "\"" {
                    break
                }
            }
        } else if c == "," {
            // 逗号后跳过空白，若紧跟 `}` 或 `]` 则为尾逗号，丢弃
            var j = i + 1
            while j < chars.count, chars[j].isWhitespace { j += 1 }
            if j < chars.count, chars[j] == "}" || chars[j] == "]" {
                i += 1
            } else {
                out.append(c)
                i += 1
            }
        } else {
            out.append(c)
            i += 1
        }
    }
    return String(out)
}
