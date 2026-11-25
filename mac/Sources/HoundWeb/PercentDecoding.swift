import Foundation

/// 对 percent-encoding 做宽松解码：合法的 `%XX` 转为字节，非法的 `%` 原样保留。
/// 解码后的字节按 UTF-8 解释，无法解释的序列以替换字符表示。
func percentDecoded(_ value: String) -> String {
    guard value.contains("%") else { return value }

    let source = Array(value.utf8)
    var bytes: [UInt8] = []
    bytes.reserveCapacity(source.count)

    var index = 0
    while index < source.count {
        let byte = source[index]
        if byte == 0x25, index + 2 < source.count,
           let high = hexValue(source[index + 1]),
           let low = hexValue(source[index + 2]) {
            bytes.append(high << 4 | low)
            index += 3
        } else {
            bytes.append(byte)
            index += 1
        }
    }
    return String(decoding: bytes, as: UTF8.self)
}

private func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 0x30 ... 0x39: return byte - 0x30
    case 0x41 ... 0x46: return byte - 0x41 + 10
    case 0x61 ... 0x66: return byte - 0x61 + 10
    default: return nil
    }
}
