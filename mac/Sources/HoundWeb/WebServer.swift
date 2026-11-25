import Foundation
import Network

public enum WebServerState: Equatable, Sendable {
    case idle
    case starting
    case running(port: UInt16)
    case failed(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    /// 实际监听端口；仅在 `.running` 时有值。
    public var runningPort: UInt16? {
        if case .running(let port) = self { return port }
        return nil
    }

    /// 失败原因；仅在 `.failed` 时有值。
    public var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

/// 只监听 127.0.0.1 的只读 HTTP 服务。每个连接只处理一个请求，响应后立即关闭。
@MainActor
public final class WebServer {
    public private(set) var state: WebServerState = .idle {
        didSet {
            guard state != oldValue else { return }
            onStateChange?(state)
        }
    }

    /// 状态变化回调，始终在主线程调用。
    public var onStateChange: ((WebServerState) -> Void)?

    /// 请求的端口；0 表示由系统分配，实际端口见 `.running(port:)`。
    public let port: UInt16

    private let router: WebRouter
    private let queue = DispatchQueue(label: "com.houndclasstable.web", qos: .userInitiated)
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var generation = 0

    public init(port: UInt16, webRoot: URL?, dataSource: any WebDataSource) {
        self.port = port
        self.router = WebRouter(dataSource: dataSource,
                                staticFiles: StaticFileResolver(root: webRoot))
    }

    public func start() {
        guard listener == nil else { return }

        generation &+= 1
        let generation = generation
        state = .starting

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let nwPort = NWEndpoint.Port(rawValue: port) ?? .any
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: nwPort)

        do {
            // 端口已由 requiredLocalEndpoint 指定；再给 NWListener 传 on: 会抛 EINVAL。
            let listener = try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection, generation: generation)
            }
            listener.stateUpdateHandler = { [weak self, weak listener] newState in
                guard let listener else { return }
                self?.listenerStateChanged(newState, generation: generation, listener: listener)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    public func stop() {
        generation &+= 1
        listener?.cancel()
        listener = nil
        for connection in connections.values {
            connection.cancel()
        }
        connections.removeAll()
        state = .idle
    }

    // MARK: - 连接处理（网络队列）

    private nonisolated func accept(_ connection: NWConnection, generation: Int) {
        connection.start(queue: queue)
        Task { @MainActor [weak self] in
            guard let self, self.generation == generation, self.listener != nil else {
                connection.cancel()
                return
            }
            self.connections[ObjectIdentifier(connection)] = connection
        }
        receive(on: connection, buffer: Data(), generation: generation)
    }

    /// 在连接队列上累积请求头，读到空行后把路由与发送交给主线程。
    private nonisolated func receive(on connection: NWConnection, buffer: Data,
                                     generation: Int) {
        connection.receive(minimumIncompleteLength: 1,
                           maximumLength: HTTPConnectionLimits.receiveChunkBytes) {
            [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            var buffer = buffer
            if let data { buffer.append(data) }

            if let separator = buffer.range(of: HTTPConnectionLimits.headerSeparator) {
                let headerBlock = Data(buffer[..<separator.lowerBound])
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    self.handle(headerBlock: headerBlock, on: connection,
                                generation: generation)
                }
                return
            }

            if buffer.count > HTTPConnectionLimits.maximumHeaderBytes {
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    self.send(.badRequest("Request header too large"), on: connection,
                              method: "GET", generation: generation)
                }
                return
            }

            if error != nil || isComplete || data?.isEmpty != false {
                Task { @MainActor [weak self] in
                    guard let self else {
                        connection.cancel()
                        return
                    }
                    self.close(connection)
                }
                return
            }

            self.receive(on: connection, buffer: buffer, generation: generation)
        }
    }

    private nonisolated func listenerStateChanged(_ newState: NWListener.State,
                                                  generation: Int,
                                                  listener: NWListener) {
        switch newState {
        case .ready:
            let boundPort = listener.port?.rawValue
            Task { @MainActor [weak self] in
                self?.applyReady(generation: generation, boundPort: boundPort)
            }
        case .failed(let error):
            let message = error.localizedDescription
            Task { @MainActor [weak self] in
                self?.applyFailure(generation: generation, message: message)
            }
        case .waiting(let error):
            let message = error.localizedDescription
            Task { @MainActor [weak self] in
                self?.applyWaiting(generation: generation, message: message)
            }
        case .cancelled:
            Task { @MainActor [weak self] in
                self?.applyCancelled(generation: generation)
            }
        default:
            break
        }
    }

    // MARK: - 主线程路由与响应

    private func handle(headerBlock: Data, on connection: NWConnection, generation: Int) {
        guard generation == self.generation, listener != nil else {
            close(connection)
            return
        }

        guard let request = HTTPRequest(headerBlock: headerBlock) else {
            send(.badRequest("Malformed HTTP request"), on: connection,
                 method: "GET", generation: generation)
            return
        }

        send(router.respond(to: request), on: connection,
             method: request.method, generation: generation)
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection,
                      method: String, generation: Int) {
        guard generation == self.generation, listener != nil else {
            close(connection)
            return
        }

        let data = response.serialized(forMethod: method)
        connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            connection.cancel()
            Task { @MainActor [weak self] in
                self?.connections.removeValue(forKey: ObjectIdentifier(connection))
            }
        })
    }

    private func close(_ connection: NWConnection) {
        connection.cancel()
        connections.removeValue(forKey: ObjectIdentifier(connection))
    }

    // MARK: - 监听器状态

    private func applyReady(generation: Int, boundPort: UInt16?) {
        guard generation == self.generation, listener != nil else { return }
        guard case .starting = state else { return }
        state = .running(port: boundPort ?? port)
    }

    private func applyFailure(generation: Int, message: String) {
        guard generation == self.generation, state != .idle else { return }
        listener?.cancel()
        listener = nil
        state = .failed(message)
    }

    /// 端口被占用在部分系统上以 `.waiting` 出现；从未就绪时按失败处理，不自动换端口。
    private func applyWaiting(generation: Int, message: String) {
        guard generation == self.generation else { return }
        guard case .starting = state else { return }
        listener?.cancel()
        listener = nil
        state = .failed(message)
    }

    private func applyCancelled(generation: Int) {
        guard generation == self.generation else { return }
        listener = nil
        if case .failed = state { return }
        if case .idle = state { return }
        state = .idle
    }
}

private enum HTTPConnectionLimits {
    static let headerSeparator = Data("\r\n\r\n".utf8)
    static let receiveChunkBytes = 16 * 1024
    static let maximumHeaderBytes = 64 * 1024
}
