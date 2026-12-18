import AppKit
import HoundCore
import SwiftUI
import UniformTypeIdentifiers

/// 多课表选择、导入、导出与删除窗口。
struct ScheduleLibraryView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var pendingAction: PendingAction?
    @State private var pendingDelete: ScheduleLibraryEntry?
    @State private var renamingEntry: ScheduleLibraryEntry?
    @State private var renameText = ""
    @State private var errorMessage: String?

    private enum PendingAction {
        case switchTo(String)
        case importFrom(URL)
        case delete(String, deleteCloud: Bool)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("课表")
                    .font(.title3.bold())
                Spacer()
                Button {
                    createBlankSchedule()
                } label: {
                    Label("新建", systemImage: "plus")
                }
                Button {
                    chooseImportFile()
                } label: {
                    Label("导入课表…", systemImage: "square.and.arrow.down")
                }
            }
            .alert("重命名课表", isPresented: renameAlertBinding) {
                TextField("课表名称", text: $renameText)
                Button("保存") { confirmRename() }
                Button("取消", role: .cancel) { renamingEntry = nil }
            } message: {
                Text("修改显示名称，不改文件名。")
            }
            Text("选择要加载的课表。每份课表保存在本机，可独立配置 WebDAV 同步。")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.scheduleEntries) { entry in
                        row(entry)
                        if entry.id != model.scheduleEntries.last?.id {
                            Divider()
                        }
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 300)
            .alert("删除课表", isPresented: deleteAlertBinding) {
                if let entry = pendingDelete, model.hasCloudSync(id: entry.id) {
                    Button("同时删除云端", role: .destructive) {
                        confirmDelete(deleteCloud: true)
                    }
                    Button("仅删除本地", role: .destructive) {
                        confirmDelete(deleteCloud: false)
                    }
                } else {
                    Button("删除", role: .destructive) {
                        confirmDelete(deleteCloud: false)
                    }
                }
                Button("取消", role: .cancel) { pendingDelete = nil }
            } message: {
                if let entry = pendingDelete {
                    if model.hasCloudSync(id: entry.id) {
                        Text("确定删除「\(entry.name)」吗？这份课表已配置 WebDAV 同步，可以同时删除云端文件。")
                    } else {
                        Text("确定删除「\(entry.name)」吗？本地文件会被删除，且不可恢复。")
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("在访达中显示课表文件夹") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.libraryRootURL])
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 480)
        .alert("有未保存的修改", isPresented: dirtyAlertBinding) {
            Button("保存并继续") { saveThenPerform() }
            Button("丢弃修改", role: .destructive) { performPending() }
            Button("取消", role: .cancel) { pendingAction = nil }
        } message: {
            Text("当前课表有未保存的修改。继续操作前要保存吗？")
        }
    }

    private var dirtyAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingAction != nil },
            set: { presented in
                if !presented { pendingAction = nil }
            }
        )
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { presented in
                if !presented { pendingDelete = nil }
            }
        )
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { renamingEntry != nil },
            set: { presented in
                if !presented { renamingEntry = nil }
            }
        )
    }

    private func row(_ entry: ScheduleLibraryEntry) -> some View {
        let active = entry.id == model.activeScheduleID
        return HStack(spacing: 6) {
            Button {
                requestSwitch(entry)
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(active ? Color.accentColor : Color.clear)
                        .frame(width: 6, height: 6)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.name)
                            .font(.body.weight(active ? .semibold : .regular))
                        Text(subtitle(for: entry))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                renamingEntry = entry
                renameText = entry.name
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("重命名课表")

            Button {
                duplicateSchedule(entry)
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.borderless)
            .help("复制课表")

            Button {
                exportSchedule(entry)
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.borderless)
            .help("导出课表")

            if model.scheduleEntries.count > 1 {
                Button {
                    pendingDelete = entry
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("删除课表")
            }
        }
    }

    private func subtitle(for entry: ScheduleLibraryEntry) -> String {
        var parts: [String] = []
        if let start = entry.semesterStart, !start.isEmpty {
            parts.append("学期起始 \(start)")
        }
        parts.append(model.hasCloudSync(id: entry.id) ? "已配置同步" : "未同步")
        return parts.joined(separator: " · ")
    }

    private func createBlankSchedule() {
        errorMessage = nil
        do {
            try model.createBlankSchedule()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func duplicateSchedule(_ entry: ScheduleLibraryEntry) {
        errorMessage = nil
        do {
            try model.duplicateSchedule(id: entry.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func confirmRename() {
        guard let entry = renamingEntry else { return }
        let newName = renameText
        do {
            try model.renameSchedule(id: entry.id, to: newName)
            renamingEntry = nil
            errorMessage = nil
        } catch {
            renamingEntry = nil
            errorMessage = error.localizedDescription
        }
    }

    private func requestSwitch(_ entry: ScheduleLibraryEntry) {
        guard entry.id != model.activeScheduleID else { return }
        if model.isDirty {
            pendingAction = .switchTo(entry.id)
        } else {
            perform(.switchTo(entry.id))
        }
    }

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.title = "导入课表"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.json]
        if let jsonc = UTType(filenameExtension: "jsonc") {
            types.append(jsonc)
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if model.isDirty {
            pendingAction = .importFrom(url)
        } else {
            perform(.importFrom(url))
        }
    }

    private func exportSchedule(_ entry: ScheduleLibraryEntry) {
        let panel = NSSavePanel()
        panel.title = "导出课表"
        panel.nameFieldStringValue = suggestedFileName(entry.name)
        var types: [UTType] = [.json]
        if let jsonc = UTType(filenameExtension: "jsonc") {
            types.append(jsonc)
        }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.exportSchedule(id: entry.id, to: url)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func suggestedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? "课表" : cleaned) + ".jsonc"
    }

    private func confirmDelete(deleteCloud: Bool) {
        guard let entry = pendingDelete else { return }
        pendingDelete = nil
        if entry.id == model.activeScheduleID && model.isDirty {
            pendingAction = .delete(entry.id, deleteCloud: deleteCloud)
        } else {
            perform(.delete(entry.id, deleteCloud: deleteCloud))
        }
    }

    private func saveThenPerform() {
        guard let action = pendingAction else { return }
        pendingAction = nil
        model.save()
        if model.isDirty || model.saveError != nil || model.pendingSaveConflict {
            errorMessage = model.saveError ?? "保存失败，未继续操作"
            return
        }
        perform(action)
    }

    private func performPending() {
        guard let action = pendingAction else { return }
        pendingAction = nil
        perform(action)
    }

    private func perform(_ action: PendingAction) {
        errorMessage = nil
        switch action {
        case .switchTo(let id):
            do {
                try model.switchSchedule(id: id)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .importFrom(let url):
            do {
                try model.importSchedule(from: url)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        case .delete(let id, let deleteCloud):
            Task { @MainActor in
                do {
                    try await model.deleteSchedule(id: id, deleteCloud: deleteCloud)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
