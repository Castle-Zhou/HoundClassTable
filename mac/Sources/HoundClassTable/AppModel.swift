import Combine
import Foundation
import HoundCore

/// 今日某时间点的展示数据。
struct TodayEntry: Identifiable {
    /// 时间点 id。
    let id: String
    let timeEntry: Schedule.TimeEntry
    let entry: ClassEntry
}

/// 应用运行状态：课表文件加载、监听、时间刷新与当前显示周次。
@MainActor
final class AppModel: ObservableObject {
    /// 当前有效课表。加载失败时保留上一次成功的结果。
    @Published private(set) var schedule: Schedule?
    /// 文件读取或解析错误；成功后清空。
    @Published private(set) var loadError: String?
    /// 当前时刻的周次、当前课、当前休息时段与下一课。
    @Published private(set) var now: NowResult?
    /// 界面正在展示的周次。
    @Published private(set) var displayWeek: Int = 1
    /// 是否让 displayWeek 自动跟随当前周次。
    @Published private(set) var followsCurrentWeek = true

    let fileURL: URL

    private var fileWatcher: DispatchSourceFileSystemObject?
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var reloadTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var reloadAttempt = 0

    init() {
        fileURL = resolveScheduleURL()
        ensureFileExists()
        reload()
        startWatching()
        startTicking()
    }

    // MARK: - 首次启动

    private func ensureFileExists() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)

        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }

        if let sample = Self.sampleScheduleText() {
            try? sample.write(to: fileURL, atomically: true, encoding: .utf8)
        } else {
            try? Self.fallbackSchedule.write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }

    private static func sampleScheduleText() -> String? {
        for subdirectory in ["Resources", nil] {
            if let url = Bundle.module.url(forResource: "sample.schedule",
                                           withExtension: "jsonc",
                                           subdirectory: subdirectory),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                return text
            }
        }
        return nil
    }

    /// 资源缺失时的最小可用课表，保证首次启动不会没有文件。
    private static let fallbackSchedule = """
    {
      "formatVersion": 2,
      "meta": {
        "name": "我的课表",
        "semesterStart": "2025-09-01",
        "defaultTimeLayout": "regular"
      },
      "timeLayouts": {
        "regular": {
          "name": "常规作息",
          "entries": [
            { "id": "p1", "name": "第 1 节", "type": "class", "start": "08:00", "end": "08:45" }
          ]
        }
      },
      "subjects": {},
      "grid": {}
    }
    """

    // MARK: - 加载

    /// 重新读取课表文件。读取失败时短暂重试一次，仍失败则保留上一次有效课表并记录错误。
    func reload() {
        reloadAttempt += 1
        do {
            let text = try String(contentsOf: fileURL, encoding: .utf8)
            let parsed = try parseSchedule(jsonc: text)
            schedule = parsed
            loadError = nil
            reloadAttempt = 0
            restartFileWatcher()
            refreshNow()
        } catch {
            if reloadAttempt <= 1 {
                reloadTask?.cancel()
                reloadTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    self?.reload()
                }
                return
            }
            reloadAttempt = 0
            loadError = "无法加载课表：\(error.localizedDescription)"
        }
    }

    /// 用当前时刻重算周次、当前课、当前休息时段与下一课。
    func refreshNow() {
        guard let schedule else { return }
        let instant = ScheduleInstant(date: Date(), timeZone: .current)
        let result = currentAndNext(schedule: schedule, at: instant,
                                    layoutId: schedule.meta.defaultTimeLayout)
        now = result
        if followsCurrentWeek {
            displayWeek = result.week
        }
    }

    // MARK: - 时间表

    /// 当前生效的时间表：v2 默认使用 meta.defaultTimeLayout。
    var timeLayout: Schedule.TimeLayout? {
        guard let schedule else { return nil }
        return schedule.timeLayouts[schedule.meta.defaultTimeLayout]
    }

    // MARK: - 周次导航

    var maxWeek: Int {
        guard let schedule else { return max(displayWeek, 1) }
        var maximum = now?.week ?? 1
        for cells in schedule.grid.values {
            for rules in cells.values {
                for rule in rules {
                    for weeks in parseWeeks(rule.weeks) {
                        maximum = max(maximum, weeks.upperBound)
                    }
                }
            }
        }
        return maximum
    }

    func goToPreviousWeek() {
        followsCurrentWeek = false
        displayWeek = max(1, displayWeek - 1)
    }

    func goToNextWeek() {
        followsCurrentWeek = false
        displayWeek = min(maxWeek, displayWeek + 1)
    }

    func backToCurrentWeek() {
        followsCurrentWeek = true
        displayWeek = now?.week ?? 1
    }

    // MARK: - 查询辅助

    /// 展示用：取某天某时间点在指定周的课（含连堂覆盖解析）。
    func entry(dayKey: String, slotId: String, week: Int) -> ClassEntry? {
        guard let schedule else { return nil }
        return resolveEntry(schedule: schedule, dayKey: dayKey, slotId: slotId, week: week,
                            layoutId: schedule.meta.defaultTimeLayout)
    }

    func subject(for entry: ClassEntry) -> Schedule.Subject? {
        schedule?.subjects[entry.subject]
    }

    /// 按时间点 id 在当前时间表中查起止时间。
    func timeEntry(for entry: ClassEntry) -> Schedule.TimeEntry? {
        timeLayout?.entries.first { $0.id == entry.slot }
    }

    /// 连堂块包含的 class 时间点 id，按当前时间表顺序；span == 1 或无法解析时只含当前节。
    func blockSlots(for entry: ClassEntry) -> [String] {
        guard let entries = timeLayout?.entries.filter({ $0.type == .`class` }),
              let startIndex = entries.firstIndex(where: { $0.id == entry.blockStart })
        else { return [entry.slot] }
        let endIndex = min(startIndex + max(entry.span, 1), entries.count)
        return entries[startIndex..<endIndex].map(\.id)
    }

    /// 连堂块的显示标题，如“第3-4节”；span == 1 时返回当前节名称。
    func blockTitle(for entry: ClassEntry) -> String {
        guard entry.span > 1,
              let entries = timeLayout?.entries.filter({ $0.type == .`class` }),
              let startIndex = entries.firstIndex(where: { $0.id == entry.blockStart })
        else { return entry.slotName }

        let endIndex = min(startIndex + entry.span - 1, entries.count - 1)
        let firstName = entries[startIndex].name
        let lastName = entries[endIndex].name
        if let first = Self.numberToken(in: firstName), let last = Self.numberToken(in: lastName) {
            return "第\(first)-\(last)节"
        }
        return "\(firstName)–\(lastName)"
    }

    /// 从“第3节”这类名称中取出数字部分，用于生成显示范围。
    private static func numberToken(in name: String) -> String? {
        let digits = name.filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }

    /// 今天的课程（按当前时间表的 class entry 顺序，包含已结束的课）。
    var todayEntries: [TodayEntry] {
        guard let schedule, let now, let layout = timeLayout else { return [] }
        let instant = ScheduleInstant(date: Date(), timeZone: .current)
        return layout.entries.compactMap { timeEntry in
            guard timeEntry.type == .`class`,
                  let entry = resolveEntry(schedule: schedule, dayKey: instant.weekdayKey,
                                           slotId: timeEntry.id, week: now.week,
                                           layoutId: schedule.meta.defaultTimeLayout)
            else { return nil }
            return TodayEntry(id: timeEntry.id, timeEntry: timeEntry, entry: entry)
        }
    }

    /// 菜单栏标题：正在上课时显示科目名（连堂时带块范围），否则显示“课表”。
    var menuBarTitle: String {
        guard let current = now?.current else { return "课表" }
        let name = subject(for: current)?.name ?? current.subject
        return current.span > 1 ? "\(name) \(blockTitle(for: current))" : name
    }

    // MARK: - 文件监听

    private func startWatching() {
        startFileWatcher()
        startDirectoryWatcher()
    }

    private func startFileWatcher() {
        fileWatcher?.cancel()
        let fd = open(fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename, .revoke],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in self?.scheduleReload() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        fileWatcher = source
    }

    /// 目录监听用于捕获编辑器保存时的临时文件替换与删除重建。
    private func startDirectoryWatcher() {
        let directory = fileURL.deletingLastPathComponent()
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor in
                self?.scheduleReload()
                self?.startFileWatcher()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        directoryWatcher = source
    }

    private func restartFileWatcher() {
        startFileWatcher()
    }

    /// 150ms 防抖，避免一次保存触发多次读取。
    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }

    private func startTicking() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.refreshNow()
            }
        }
    }
}

extension BreakEntry {
    /// 界面展示的休息状态标题：午餐显示“午餐中”，其他 break 显示“休息中”。
    var displayTitle: String {
        name.contains("午餐") ? "午餐中" : "休息中"
    }
}
