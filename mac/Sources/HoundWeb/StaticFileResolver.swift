import Foundation

/// 把 URL path 映射到静态资源根目录下的文件。
///
/// 只接受文件：目录、不存在的路径、包含 `..` 的路径段、解码后含 NUL 的路径，
/// 以及符号链接解析后落在 root 之外的路径都返回 nil。不实现 SPA fallback。
public struct StaticFileResolver: Sendable {
    public let root: URL?

    public init(root: URL?) {
        self.root = root
    }

    /// 返回文件 URL 与 Content-Type；`/` 映射到 `index.html`。
    public func resolve(path: String) -> (url: URL, contentType: String)? {
        guard let root, let fileURL = fileURL(for: path, root: root) else { return nil }

        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else { return nil }
        return (fileURL, MimeTypes.contentType(for: fileURL))
    }

    /// 读取静态文件；无法解析或读取失败时返回 nil。
    public func read(path: String) -> (data: Data, contentType: String)? {
        guard let resolved = resolve(path: path),
              let data = try? Data(contentsOf: resolved.url) else { return nil }
        return (data, resolved.contentType)
    }

    private func fileURL(for path: String, root: URL) -> URL? {
        let decoded = percentDecoded(path)
        let pathOnly = decoded.firstIndex(of: "?").map { String(decoded[..<$0]) } ?? decoded

        guard pathOnly.hasPrefix("/"), !pathOnly.contains("\0") else { return nil }

        var components: [String] = []
        for segment in pathOnly.split(separator: "/", omittingEmptySubsequences: true) {
            let component = String(segment)
            guard !component.contains("..") else { return nil }
            if component == "." { continue }
            components.append(component)
        }

        let candidate = components.isEmpty
            ? root.appending(path: "index.html")
            : components.reduce(root) { $0.appending(path: $1) }

        guard isContained(candidate, in: root) else { return nil }
        return candidate
    }

    /// 标准化并解析符号链接后做前缀检查，防止 `..` 之外的链接逃逸。
    private func isContained(_ candidate: URL, in root: URL) -> Bool {
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let candidatePath = candidate.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        return candidatePath.hasPrefix(prefix)
    }
}
