import Combine
import Foundation
import HoundCore

/// 连堂块中一个实际的上课时间段。
struct TodayBlockSegment: Identifiable, Equatable {
    let id: String
    let startMinutes: Int
    let endMinutes: Int
}

/// 今日的一个课程块（连堂只出现一次）。
struct TodayBlock: Identifiable {
    /// 连堂起点的时间点 id。
    let id: String
    let start: String
    let end: String
    let startMinutes: Int
    let endMinutes: Int
    /// 各节实际时间段；连堂中间的短课间表现为相邻 segment 之间的空隙。
    let segments: [TodayBlockSegment]
    /// “第3节”或“第3-4节”。
    let title: String
    let entry: ClassEntry
    let subject: Schedule.Subject?
    let isCurrent: Bool
}

/// Bar 的三种展示状态。
enum BarPhase {
    case current(TodayBlock)
    case next(TodayBlock, minutesUntil: Int)
    case finished
}

/// 课表操作失败原因。
enum AppModelError: LocalizedError {
    case scheduleNotLoaded
    case unsavedChanges
    case scheduleNotFound
    case emptyScheduleName
    case invalidScheduleFile

    var errorDescription: String? {
        switch self {
        case .scheduleNotLoaded:
            return "课表尚未加载，无法编辑"
        case .unsavedChanges:
            return "有未保存的修改，请先保存或丢弃后再继续"
        case .scheduleNotFound:
            return "找不到课表"
        case .emptyScheduleName:
            return "课表名称不能为空"
        case .invalidScheduleFile:
            return "无法读取课表文件"
        }
    }
}

/// 应用运行状态：课表文件加载、监听、时间刷新与当前显示周次。
@MainActor
final class AppModel: ObservableObject {
    /// 当前有效课表。加载失败时保留上一次成功的结果；修改只通过编辑 API 落地。
    @Published private(set) var schedule: Schedule?
    /// 文件读取或解析错误；成功后清空。
    @Published private(set) var loadError: String?
    /// 当前时刻的周次、当前课、当前休息时段与下一课。
    @Published private(set) var now: NowResult?
    /// 本地多课表库中的全部课表。
    @Published private(set) var scheduleEntries: [ScheduleLibraryEntry] = []
    /// 当前加载的课表 id。
    @Published private(set) var activeScheduleID: String = ""
    /// 界面正在展示的周次。
    @Published private(set) var displayWeek: Int = 1
    /// 是否让 displayWeek 自动跟随当前周次。
    @Published private(set) var followsCurrentWeek = true
    /// 内存中有尚未写盘的修改。
    @Published private(set) var isDirty = false
    /// 最近一次写盘失败的原因；写盘成功后清空。
    @Published private(set) var saveError: String?
    /// 存在未保存修改时，磁盘文件被外部改动。
    @Published private(set) var externalChangeDetected = false
    /// 保存时发现磁盘文本与加载基线不一致，等待用户决定如何处理。
    @Published private(set) var pendingSaveConflict = false

    @Published private(set) var fileURL: URL
    private let library: ScheduleLibrary

    /// 课表库根目录。
    var libraryRootURL: URL { library.root }
    /// 当前课表独立的同步配置路径。
    var syncSettingsURL: URL { library.syncSettingsURL(for: fileURL) }
    /// 当前课表默认的云端路径。
    var syncDefaultRemotePath: String { defaultRemotePath(forScheduleURL: fileURL) }

    /// 给只读 Web 视图取指定课表；当前课表使用内存内容，其他课表读取磁盘文本。
    func scheduleForViewing(id: String?) -> Schedule? {
        guard let id else { return schedule }
        if id == activeScheduleID { return schedule }
        guard let entry = library.entry(id: id),
              let text = try? String(contentsOf: entry.url, encoding: .utf8) else { return nil }
        return try? parseSchedule(jsonc: text)
    }

    /// 保存成功后调用；用于触发自动同步等副作用。
    var onDidSave: (() -> Void)?
    /// 切换或删除当前课表后调用；用于刷新同步配置。
    var onActiveScheduleChanged: (() -> Void)?
    /// 当前课/下一节或今日课程变化后调用；用于同步菜单栏项宽度。
    var onLayoutChanged: (() -> Void)?

    private var fileStore: ScheduleFileStore
    /// 最近一次成功加载或保存时的文件文本，用于判断磁盘是否被外部修改。
    private var loadedText: String?

    private var fileWatcher: DispatchSourceFileSystemObject?
    private var directoryWatcher: DispatchSourceFileSystemObject?
    private var reloadTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var reloadAttempt = 0

    init() {
        let library = ScheduleLibrary(root: defaultLibraryRootURL())
        self.library = library
        try? library.migrateLegacyLayout()
        if library.entries().isEmpty {
            let sampleURL = library.schedulesDirectory.appending(path: "schedule.jsonc")
            try? ScheduleFileStore(url: sampleURL).save(
                text: Self.sampleScheduleText() ?? Self.fallbackSchedule
            )
            try? library.setActive(id: "schedule.jsonc")
        }
        let active = library.activeEntry()
        fileURL = active.url
        activeScheduleID = active.id
        fileStore = ScheduleFileStore(url: active.url)
        reload()
        refreshScheduleEntries()
        startWatching()
        startTicking()
    }

    // MARK: - 多课表

    /// 刷新课表列表与当前选中项；解析失败的文件用文件名兜底。
    private func refreshScheduleEntries() {
        scheduleEntries = library.entries()
        let current = fileURL.standardizedFileURL
        activeScheduleID = scheduleEntries.first {
            $0.url.standardizedFileURL == current
        }?.id ?? library.activeEntry().id
    }

    /// 切换当前加载的课表；有未保存修改时抛错且不切换。
    func switchSchedule(id: String) throws {
        guard !isDirty else { throw AppModelError.unsavedChanges }
        guard let entry = library.entry(id: id) else {
            throw AppModelError.scheduleNotFound
        }
        guard entry.id != activeScheduleID else { return }
        try library.setActive(id: entry.id)
        activeScheduleID = entry.id
        fileURL = entry.url
        fileStore = ScheduleFileStore(url: entry.url)
        loadedText = nil
        schedule = nil
        isDirty = false
        pendingSaveConflict = false
        externalChangeDetected = false
        saveError = nil
        loadError = nil
        followsCurrentWeek = true
        restartWatchers()
        reload()
        refreshScheduleEntries()
        onActiveScheduleChanged?()
    }

    /// 从外部文件导入课表并切换到它；有未保存修改或内容非法时抛错。
    @discardableResult
    func importSchedule(from url: URL) throws -> ScheduleLibraryEntry {
        guard !isDirty else { throw AppModelError.unsavedChanges }
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            throw ScheduleLibraryError.invalidUTF8(url: url)
        }
        let entry = try library.importSchedule(sourceName: url.lastPathComponent, text: text)
        try switchSchedule(id: entry.id)
        refreshScheduleEntries()
        return entry
    }

    /// 某份课表是否已配置 WebDAV 同步。
    func hasCloudSync(id: String) -> Bool {
        guard let entry = library.entry(id: id) else { return false }
        let store = SyncSettingsStore(url: library.syncSettingsURL(for: entry.url))
        let settings = try? store.load(defaultRemotePath: defaultRemotePath(forScheduleURL: entry.url))
        return settings?.isConfigured ?? false
    }

    /// 查找其他课表中已经使用同一服务器与远端路径的课表名。
    func conflictingScheduleName(server: String, remotePath: String, excluding id: String) -> String? {
        let normalizedServer = normalizedServerValue(server)
        let normalizedPath = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        for entry in library.entries() where entry.id != id {
            let store = SyncSettingsStore(url: library.syncSettingsURL(for: entry.url))
            guard let settings = try? store.load(
                defaultRemotePath: defaultRemotePath(forScheduleURL: entry.url)
            ), settings.isConfigured else { continue }
            if normalizedServerValue(settings.server) == normalizedServer,
               settings.normalizedRemotePath == normalizedPath {
                return entry.name
            }
        }
        return nil
    }

    private func normalizedServerValue(_ value: String) -> String {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") {
            text.removeLast()
        }
        return text
    }

    /// 新建一份空白课表：沿用当前课表的作息时间，不包含科目与课程。
    @discardableResult
    func createBlankSchedule() throws -> ScheduleLibraryEntry {
        guard let current = schedule else { throw AppModelError.scheduleNotLoaded }
        let name = uniqueDisplayName(base: "新课表")
        let blank = Schedule(
            meta: Schedule.Meta(
                name: name,
                semesterStart: current.meta.semesterStart,
                defaultTimeLayout: current.meta.defaultTimeLayout
            ),
            timeLayouts: current.timeLayouts,
            dayLayouts: current.dayLayouts,
            subjects: [:],
            grid: [:]
        )
        let entry = try library.importSchedule(
            sourceName: scheduleFileName(from: name),
            text: serializeSchedule(blank)
        )
        refreshScheduleEntries()
        return entry
    }

    /// 复制指定课表；当前课表使用内存内容，其他课表读取磁盘文本。
    @discardableResult
    func duplicateSchedule(id: String) throws -> ScheduleLibraryEntry {
        let source: Schedule
        if id == activeScheduleID, let current = schedule {
            source = current
        } else {
            guard let entry = library.entry(id: id) else { throw AppModelError.scheduleNotFound }
            guard let text = try? String(contentsOf: entry.url, encoding: .utf8),
                  let parsed = try? parseSchedule(jsonc: text) else {
                throw AppModelError.invalidScheduleFile
            }
            source = parsed
        }
        let name = uniqueDisplayName(base: "\(source.meta.name) 副本")
        var copy = source
        copy.meta.name = name
        let entry = try library.importSchedule(
            sourceName: scheduleFileName(from: name),
            text: serializeSchedule(copy)
        )
        refreshScheduleEntries()
        return entry
    }

    /// 修改课表显示名（meta.name），不改文件名；当前课表有未保存修改时拒绝。
    func renameSchedule(id: String, to newName: String) throws {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AppModelError.emptyScheduleName }
        guard let entry = library.entry(id: id) else { throw AppModelError.scheduleNotFound }
        if id == activeScheduleID {
            guard !isDirty else { throw AppModelError.unsavedChanges }
            guard let current = schedule else { throw AppModelError.scheduleNotLoaded }
            guard let disk = try? fileStore.readCurrentText(), disk == loadedText else {
                throw AppModelError.invalidScheduleFile
            }
            var updated = current
            updated.meta.name = trimmed
            let text = serializeSchedule(updated)
            try fileStore.save(text: text)
            schedule = updated
            loadedText = text
            refreshNow()
            refreshScheduleEntries()
            onDidSave?()
        } else {
            guard let text = try? String(contentsOf: entry.url, encoding: .utf8),
                  var parsed = try? parseSchedule(jsonc: text) else {
                throw AppModelError.invalidScheduleFile
            }
            parsed.meta.name = trimmed
            try ScheduleFileStore(url: entry.url).save(text: serializeSchedule(parsed))
            refreshScheduleEntries()
        }
    }

    private func uniqueDisplayName(base: String) -> String {
        let existing = Set(scheduleEntries.map(\.name))
        if !existing.contains(base) { return base }
        var index = 2
        while existing.contains("\(base) \(index)") { index += 1 }
        return "\(base) \(index)"
    }

    private func scheduleFileName(from displayName: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = displayName.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? "课表" : cleaned) + ".jsonc"
    }

    /// 删除课表；可选择同时删除远端文件，至少保留一份课表。
    func deleteSchedule(id: String, deleteCloud: Bool) async throws {
        guard let entry = library.entry(id: id) else {
            throw AppModelError.scheduleNotFound
        }
        let entries = library.entries()
        guard entries.count > 1 else {
            throw ScheduleLibraryError.cannotDeleteLastSchedule
        }
        if id == activeScheduleID, isDirty {
            throw AppModelError.unsavedChanges
        }
        if deleteCloud {
            let service = ScheduleSyncService(
                scheduleStore: ScheduleFileStore(url: entry.url),
                settingsStore: SyncSettingsStore(url: library.syncSettingsURL(for: entry.url)),
                passwordStore: KeychainPasswordStore()
            )
            try await service.deleteRemote()
        }
        if id == activeScheduleID, let next = entries.first(where: { $0.id != id }) {
            try switchSchedule(id: next.id)
        }
        try library.deleteSchedule(id: id)
        library.deleteSyncSettings(for: entry.url)
        refreshScheduleEntries()
        onActiveScheduleChanged?()
    }

    /// 导出指定课表；当前课表使用内存内容，其他课表使用磁盘文本。
    func exportSchedule(id: String, to url: URL) throws {
        guard library.entry(id: id) != nil else {
            throw AppModelError.scheduleNotFound
        }
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        if id == activeScheduleID, let schedule {
            try ScheduleFileStore(url: url).save(text: serializeSchedule(schedule))
        } else {
            try library.exportSchedule(id: id, to: url)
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
    /// 有未保存修改时不覆盖内存，只标记外部改动。
    func reload() {
        reloadAttempt += 1
        do {
            let (parsed, text) = try fileStore.load()
            if isDirty {
                if text == loadedText {
                    // 自己刚保存过：磁盘与基线一致，没有待处理的外部改动。
                    externalChangeDetected = false
                } else {
                    externalChangeDetected = true
                }
            } else {
                schedule = parsed
                loadedText = text
                externalChangeDetected = false
                saveError = nil
            }
            loadError = nil
            reloadAttempt = 0
            restartFileWatcher()
            refreshScheduleEntries()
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
    /// 不显式指定 layout，让 `currentAndNext` 按 dayLayouts 选择当天的时间表。
    func refreshNow() {
        guard let schedule else { return }
        let instant = ScheduleInstant(date: Date(), timeZone: .current)
        let result = currentAndNext(schedule: schedule, at: instant)
        now = result
        if followsCurrentWeek {
            displayWeek = result.week
        }
        onLayoutChanged?()
    }

    // MARK: - 时间表

    /// 今天的星期 key（本地墙钟）。
    var todayDayKey: String {
        ScheduleInstant(date: Date(), timeZone: .current).weekdayKey
    }

    /// 今天所在周次；尚未求值时回退到当前显示周。
    var currentWeek: Int {
        now?.week ?? displayWeek
    }

    /// 某天某周实际生效的时间表 id。
    func layoutId(for dayKey: String, week: Int) -> String {
        guard let schedule else { return "" }
        return HoundCore.layoutId(schedule: schedule, dayKey: dayKey, week: week)
    }

    /// 某天某周实际生效的时间表；课表未加载时返回 nil。
    func dayLayout(for dayKey: String, week: Int) -> Schedule.TimeLayout? {
        guard let schedule else { return nil }
        return schedule.timeLayouts[layoutId(for: dayKey, week: week)]
    }

    /// 今天生效的时间表。
    var timeLayout: Schedule.TimeLayout? {
        dayLayout(for: todayDayKey, week: currentWeek)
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
        displayWeek = max(1, displayWeek - 1)
        followsCurrentWeek = displayWeek == currentWeek
    }

    func goToNextWeek() {
        displayWeek = min(maxWeek, displayWeek + 1)
        followsCurrentWeek = displayWeek == currentWeek
    }

    func backToCurrentWeek() {
        followsCurrentWeek = true
        displayWeek = now?.week ?? 1
    }

    // MARK: - 查询辅助

    /// 展示用：取某天某时间点在指定周的课（含连堂覆盖解析），按当天生效的时间表解析。
    func entry(dayKey: String, slotId: String, week: Int) -> ClassEntry? {
        guard let schedule else { return nil }
        return resolveEntry(schedule: schedule, dayKey: dayKey, slotId: slotId, week: week,
                            layoutId: layoutId(for: dayKey, week: week))
    }

    func subject(for entry: ClassEntry) -> Schedule.Subject? {
        schedule?.subjects[entry.subject]
    }

    /// 按时间点 id 在某天实际生效的时间表中查 entry。
    func timeEntry(slotId: String, dayKey: String, week: Int) -> Schedule.TimeEntry? {
        dayLayout(for: dayKey, week: week)?.entries.first { $0.id == slotId }
    }

    /// 某条课对应的时间点，按它所在那天的时间表解析。
    func timeEntry(for entry: ClassEntry, dayKey: String, week: Int) -> Schedule.TimeEntry? {
        timeEntry(slotId: entry.slot, dayKey: dayKey, week: week)
    }

    /// 今天某条课对应的时间点。
    func timeEntry(for entry: ClassEntry) -> Schedule.TimeEntry? {
        timeEntry(for: entry, dayKey: todayDayKey, week: currentWeek)
    }

    /// 连堂块包含的 class 时间点 id，按当天生效时间表的顺序；span == 1 或无法解析时只含当前节。
    func blockSlots(for entry: ClassEntry, dayKey: String, week: Int) -> [String] {
        guard let entries = dayLayout(for: dayKey, week: week)?.entries.filter({ $0.type == .`class` }),
              let startIndex = entries.firstIndex(where: { $0.id == entry.blockStart })
        else { return [entry.slot] }
        let endIndex = min(startIndex + max(entry.span, 1), entries.count)
        return entries[startIndex..<endIndex].map(\.id)
    }

    /// 今天某条课的连堂块。
    func blockSlots(for entry: ClassEntry) -> [String] {
        blockSlots(for: entry, dayKey: todayDayKey, week: currentWeek)
    }

    /// 连堂块的显示标题，如“第3-4节”；span == 1 时返回当前节名称。
    func blockTitle(for entry: ClassEntry, dayKey: String, week: Int) -> String {
        guard entry.span > 1,
              let entries = dayLayout(for: dayKey, week: week)?.entries.filter({ $0.type == .`class` }),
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

    /// 今天某条课的连堂块标题。
    func blockTitle(for entry: ClassEntry) -> String {
        blockTitle(for: entry, dayKey: todayDayKey, week: currentWeek)
    }

    /// 从“第3节”这类名称中取出数字部分，用于生成显示范围。
    private static func numberToken(in name: String) -> String? {
        let digits = name.filter(\.isNumber)
        return digits.isEmpty ? nil : digits
    }

    /// 今天的课程块（按当天生效时间表解析，连堂合并为一项，按开始时间排序）。
    var todayBlocks: [TodayBlock] {
        guard let schedule, let now else { return [] }
        let dayKey = todayDayKey
        let week = now.week
        guard let layout = dayLayout(for: dayKey, week: week) else { return [] }
        let selectedLayoutId = layoutId(for: dayKey, week: week)
        var seen = Set<String>()
        var result: [TodayBlock] = []

        for layoutEntry in layout.entries where layoutEntry.type == .`class` {
            guard let entry = resolveEntry(schedule: schedule, dayKey: dayKey,
                                           slotId: layoutEntry.id, week: week,
                                           layoutId: selectedLayoutId),
                  seen.insert(entry.blockStart).inserted
            else { continue }

            let slots = blockSlots(for: entry, dayKey: dayKey, week: week)
            let blockEntries = slots.compactMap { slotId in
                layout.entries.first(where: { $0.id == slotId })
            }
            let segments = blockEntries.compactMap { item -> TodayBlockSegment? in
                guard let start = minutesOfDay(item.start),
                      let end = minutesOfDay(item.end),
                      end > start
                else { return nil }
                return TodayBlockSegment(id: item.id, startMinutes: start, endMinutes: end)
            }
            let start = blockEntries.first?.start ?? layoutEntry.start
            let end = blockEntries.last?.end ?? layoutEntry.end
            let startMinutes = segments.first?.startMinutes ?? minutesOfDay(start) ?? 0
            let endMinutes = segments.last?.endMinutes ?? minutesOfDay(end) ?? startMinutes
            let nowMinutes = Self.currentMinuteOfDay()
            result.append(TodayBlock(
                id: entry.blockStart,
                start: start,
                end: end,
                startMinutes: startMinutes,
                endMinutes: endMinutes,
                segments: segments,
                title: blockTitle(for: entry, dayKey: dayKey, week: week),
                entry: entry,
                subject: subject(for: entry),
                isCurrent: startMinutes <= nowMinutes && nowMinutes < endMinutes
            ))
        }

        return result.sorted { $0.startMinutes < $1.startMinutes }
    }

    // MARK: - Bar 展示

    /// 当前时刻的 Bar 状态：正在上的块、下一块或今日结束。
    var barPhase: BarPhase {
        let blocks = todayBlocks
        let nowMinutes = Self.currentMinuteOfDay()
        if let current = blocks.first(where: {
            $0.startMinutes <= nowMinutes && nowMinutes < $0.endMinutes
        }) {
            return .current(current)
        }
        if let next = blocks.first(where: { $0.startMinutes > nowMinutes }) {
            return .next(next, minutesUntil: next.startMinutes - nowMinutes)
        }
        return .finished
    }

    /// 科目简称：优先使用 subjects.shortName，未配置时自动缩写。
    func shortName(for entry: ClassEntry) -> String {
        let subject = subject(for: entry)
        if let custom = subject?.shortName?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return Self.abbreviatedName(subject?.name ?? entry.subject)
    }

    static func currentMinuteOfDay(for date: Date = Date()) -> Int {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// 去掉括号内容与结尾的 I/II/A 等编号，再取前 4 个字符。
    static func abbreviatedName(_ name: String) -> String {
        var text = name
            .replacingOccurrences(of: "（[^）]*）", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\([^)]*\\)", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = text.last, last.isASCII, last.isLetter {
            text.removeLast()
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = text.isEmpty ? name : text
        return String(base.prefix(4))
    }

    /// 菜单栏标题：正在上课时显示科目名（连堂时带块范围），否则显示“课表”。
    var menuBarTitle: String {
        guard let current = now?.current else { return "课表" }
        let name = subject(for: current)?.name ?? current.subject
        return current.span > 1 ? "\(name) \(blockTitle(for: current))" : name
    }

    // MARK: - 编辑

    /// 覆盖某天某时间点的完整规则数组；空数组表示清空该节。成功后标记未保存并刷新当前课。
    func setRules(dayKey: String, slotId: String, rules: [Schedule.Rule]) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.setRules(dayKey: dayKey, slotId: slotId, rules: rules)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 快速排课：用给定安排替换目标周次中某天的课程，成功后标记未保存并刷新当前课。
    /// 校验失败时抛错且不落地。
    func applyDaySchedule(dayKey: String, weeks: String,
                          assignments: [HoundCore.DayScheduleAssignment]) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.applyDaySchedule(dayKey: dayKey, weeks: weeks, assignments: assignments)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 新增或覆盖科目。校验失败时抛错且不落地。
    func upsertSubject(id: String, subject: Schedule.Subject) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.upsertSubject(id: id, subject: subject)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 批量提交科目新增/改名/字段修改，并迁移 grid 中的引用。
    func applySubjectChanges(_ changes: [SubjectChange]) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.applySubjectChanges(changes)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 删除未被引用的科目；仍被规则引用时抛 `ScheduleEditError.subjectInUse`。
    func deleteSubject(id: String) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.deleteSubject(id: id)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 替换整套时间表并切换默认时间表；校验失败时抛错且不落地。
    func replaceTimeLayouts(_ layouts: [String: Schedule.TimeLayout],
                            defaultLayoutId: String) throws {
        var editor = ScheduleEditor(schedule: try editableSchedule())
        try editor.replaceTimeLayouts(layouts, defaultLayoutId: defaultLayoutId)
        schedule = editor.schedule
        isDirty = true
        refreshNow()
    }

    /// 替换某星期的 dayLayouts 规则；空数组表示删除该星期配置（回退默认时间表）。
    /// 校验失败时抛错且不落地。
    func replaceDayLayouts(dayKey: String, rules: [Schedule.DayLayoutRule]) throws {
        var updated = try editableSchedule()
        if rules.isEmpty {
            updated.dayLayouts.removeValue(forKey: dayKey)
        } else {
            updated.dayLayouts[dayKey] = rules
        }
        try validateSchedule(updated)
        schedule = updated
        isDirty = true
        refreshNow()
    }

    /// 某科目在全部格子规则中的引用条数。
    func referenceCount(forSubject id: String) -> Int {
        guard let schedule else { return 0 }
        return ScheduleEditor(schedule: schedule).referenceCount(forSubject: id)
    }

    /// 某时间点在全部格子规则中的引用条数。
    func referenceCount(forEntryId id: String) -> Int {
        guard let schedule else { return 0 }
        return ScheduleEditor(schedule: schedule).referenceCount(forEntryId: id)
    }

    /// 某天某周从该节起最多能连续覆盖多少个 class 时间点，用于连堂 Stepper 的上限。
    func maxSpan(slotId: String, dayKey: String, week: Int) -> Int {
        guard let schedule else { return 0 }
        return HoundCore.maxSpan(schedule: schedule,
                                 layoutId: layoutId(for: dayKey, week: week),
                                 slotId: slotId)
    }

    /// 今天从该节起的连堂上限。
    func maxSpan(slotId: String) -> Int {
        maxSpan(slotId: slotId, dayKey: todayDayKey, week: currentWeek)
    }

    private func editableSchedule() throws -> Schedule {
        guard let schedule else { throw AppModelError.scheduleNotLoaded }
        return schedule
    }

    // MARK: - 保存

    /// 序列化并写盘；磁盘文本与加载基线不一致时转为待确认冲突，不写盘。
    func save() {
        guard let schedule else { return }
        let text = serializeSchedule(schedule)
        do {
            guard try fileStore.readCurrentText() == loadedText else {
                pendingSaveConflict = true
                return
            }
        } catch {
            saveError = "无法读取课表文件：\(error.localizedDescription)"
            return
        }
        write(text)
    }

    /// 忽略冲突检查直接写盘，丢弃磁盘上的外部改动。
    func forceSave() {
        guard let schedule else { return }
        write(serializeSchedule(schedule))
    }

    func cancelSaveConflict() {
        pendingSaveConflict = false
    }

    private func write(_ text: String) {
        do {
            try fileStore.save(text: text)
            loadedText = text
            isDirty = false
            externalChangeDetected = false
            pendingSaveConflict = false
            saveError = nil
            refreshScheduleEntries()
            refreshNow()
            onDidSave?()
        } catch {
            saveError = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 丢弃内存修改，强制按磁盘内容重新加载；失败时保留现有状态并记录错误。
    func reloadDiscardingChanges() {
        do {
            let (parsed, text) = try fileStore.load()
            schedule = parsed
            loadedText = text
            isDirty = false
            saveError = nil
            externalChangeDetected = false
            pendingSaveConflict = false
            loadError = nil
            reloadAttempt = 0
            restartFileWatcher()
            refreshScheduleEntries()
            refreshNow()
        } catch {
            loadError = "无法加载课表：\(error.localizedDescription)"
        }
    }

    /// 保留内存修改，只清掉外部改动提示。
    func dismissExternalChange() {
        externalChangeDetected = false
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

    private func restartWatchers() {
        fileWatcher?.cancel()
        fileWatcher = nil
        directoryWatcher?.cancel()
        directoryWatcher = nil
        startWatching()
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
