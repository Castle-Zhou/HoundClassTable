import Foundation
import HoundCore
import HoundWeb

@MainActor
final class MockWebDataSource: WebDataSource {
    var schedule: Data?
    var schedules: Data?
    var scheduleByID: [String: Data] = [:]
    var now: Data?
    var nowByID: [String: Data] = [:]
    var nowError: Error?
    private(set) var requestedInstants: [ScheduleInstant?] = []
    private(set) var requestedScheduleIDs: [String?] = []

    init(schedule: Data? = nil, now: Data? = nil) {
        self.schedule = schedule
        self.now = now
    }

    func scheduleJSON() -> Data? {
        schedule
    }

    func schedulesJSON() -> Data? {
        schedules
    }

    func scheduleJSON(scheduleID: String?) -> Data? {
        requestedScheduleIDs.append(scheduleID)
        if let scheduleID {
            return scheduleByID[scheduleID]
        }
        return schedule
    }

    func nowJSON(at: ScheduleInstant?) throws -> Data? {
        try nowJSON(at: at, scheduleID: nil)
    }

    func nowJSON(at: ScheduleInstant?, scheduleID: String?) throws -> Data? {
        requestedInstants.append(at)
        requestedScheduleIDs.append(scheduleID)
        if let nowError { throw nowError }
        if let scheduleID {
            return nowByID[scheduleID] ?? now
        }
        return now
    }
}

struct MockWebDataError: Error {}
