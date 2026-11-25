import Foundation
import HoundCore

/// Web 层读取课表数据的只读接口，由 App 层适配器在主线程实现。
@MainActor
public protocol WebDataSource: AnyObject {
    /// 当前课表的标准 JSON（不是 JSONC）；返回 nil 表示暂不可用。
    func scheduleJSON() -> Data?

    /// 指定时刻（nil 表示现在）的 NowResult JSON；抛出错误表示计算失败。
    func nowJSON(at: ScheduleInstant?) throws -> Data?
}
