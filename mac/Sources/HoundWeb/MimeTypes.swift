import Foundation

/// 按文件扩展名映射 Content-Type；未知扩展名回退 `application/octet-stream`。
public enum MimeTypes {
    public static func contentType(forExtension pathExtension: String) -> String {
        var ext = pathExtension.lowercased()
        if ext.hasPrefix(".") { ext.removeFirst() }

        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "json", "map": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "ico": return "image/x-icon"
        case "woff2": return "font/woff2"
        case "txt": return "text/plain; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    public static func contentType(for url: URL) -> String {
        contentType(forExtension: url.pathExtension)
    }
}
