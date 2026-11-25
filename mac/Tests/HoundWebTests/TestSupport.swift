import Foundation
import HoundCore
import HoundWeb

@MainActor
final class MockWebDataSource: WebDataSource {
    var schedule: Data?
    var now: Data?
    var nowError: Error?
    private(set) var requestedInstants: [ScheduleInstant?] = []

    init(schedule: Data? = nil, now: Data? = nil) {
        self.schedule = schedule
        self.now = now
    }

    func scheduleJSON() -> Data? {
        schedule
    }

    func nowJSON(at: ScheduleInstant?) throws -> Data? {
        requestedInstants.append(at)
        if let nowError { throw nowError }
        return now
    }
}

struct MockWebDataError: Error {}
