import Foundation
import HoundCore

/// 只读 HTTP 路由：`/api/*` 走数据源，其余路径读静态文件。不依赖真实网络，便于单测。
@MainActor
public struct WebRouter {
    private let dataSource: any WebDataSource
    private let staticFiles: StaticFileResolver

    public init(dataSource: any WebDataSource, staticFiles: StaticFileResolver) {
        self.dataSource = dataSource
        self.staticFiles = staticFiles
    }

    public func respond(to request: HTTPRequest) -> HTTPResponse {
        guard request.method == "GET" || request.method == "HEAD" else {
            return .methodNotAllowed()
        }

        switch request.path {
        case "/api/schedules":
            return respondSchedules()
        case "/api/schedule":
            return respondSchedule(query: request.query)
        case "/api/now":
            return respondNow(query: request.query)
        case "/api/health":
            return .json(Data(#"{"status":"ok"}"#.utf8))
        default:
            if request.path == "/api" || request.path.hasPrefix("/api/") {
                return .notFound()
            }
            return respondStatic(path: request.path)
        }
    }

    private func respondSchedules() -> HTTPResponse {
        guard let data = dataSource.schedulesJSON() else {
            return .serviceUnavailable("Schedules are not available")
        }
        return .json(data)
    }

    private func respondSchedule(query: [String: String]) -> HTTPResponse {
        if let scheduleID = query["id"] {
            guard !scheduleID.isEmpty else {
                return .badRequest("Invalid 'id'")
            }
            guard let data = dataSource.scheduleJSON(scheduleID: scheduleID) else {
                return .notFound()
            }
            return .json(data)
        }
        guard let data = dataSource.scheduleJSON() else {
            return .serviceUnavailable("Schedule is not available")
        }
        return .json(data)
    }

    private func respondNow(query: [String: String]) -> HTTPResponse {
        var at: ScheduleInstant?
        if let raw = query["at"] {
            guard let parsed = ScheduleInstant(iso8601: raw) else {
                return .badRequest("Invalid 'at': expected ISO 8601 date-time with time zone")
            }
            at = parsed
        }
        let scheduleID = query["id"]
        if let scheduleID, scheduleID.isEmpty {
            return .badRequest("Invalid 'id'")
        }

        do {
            guard let data = try dataSource.nowJSON(at: at, scheduleID: scheduleID) else {
                if scheduleID != nil {
                    return .notFound()
                }
                return .serviceUnavailable("Schedule is not available")
            }
            return .json(data)
        } catch {
            return .internalServerError("Failed to compute current schedule")
        }
    }

    private func respondStatic(path: String) -> HTTPResponse {
        guard let resolved = staticFiles.resolve(path: path) else {
            return .notFound()
        }
        do {
            let data = try Data(contentsOf: resolved.url)
            return HTTPResponse(status: 200,
                                headers: ["Content-Type": resolved.contentType],
                                body: data)
        } catch {
            return .internalServerError("Failed to read static file")
        }
    }


}
