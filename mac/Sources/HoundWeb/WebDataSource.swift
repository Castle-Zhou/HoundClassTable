import Foundation
import HoundCore

/// Web 层读取课表数据的只读接口，由 App 层适配器在主线程实现。
@MainActor
public protocol WebDataSource: AnyObject {
    /// 当前课表的标准 JSON（不是 JSONC）；返回 nil 表示暂不可用。
    func scheduleJSON() -> Data?

    /// 指定时刻（nil 表示现在）的 NowResult JSON；抛出错误表示计算失败。
    func nowJSON(at: ScheduleInstant?) throws -> Data?

    /// 全部本地课表的摘要 JSON；返回 nil 表示暂不可用。
    func schedulesJSON() -> Data?

    /// 指定课表（nil 表示当前课表）的标准 JSON；找不到时返回 nil。
    func scheduleJSON(scheduleID: String?) -> Data?

    /// 指定课表（nil 表示当前课表）的 NowResult JSON。
    func nowJSON(at: ScheduleInstant?, scheduleID: String?) throws -> Data?
}

public extension WebDataSource {
    func schedulesJSON() -> Data? { nil }
    func scheduleJSON(scheduleID: String?) -> Data? { scheduleJSON() }
    func nowJSON(at: ScheduleInstant?, scheduleID: String?) throws -> Data? {
        try nowJSON(at: at)
    }
}
