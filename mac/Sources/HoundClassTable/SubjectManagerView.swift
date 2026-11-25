import Foundation
import HoundCore
import SwiftUI

/// 科目管理 sheet：左侧按名称排序的科目列表，右侧编辑表单。
/// 修改先保留在按科目稳定的草稿键下，切换科目不会丢失；保存时统一提交。
/// 科目 id 可以修改，保存时会自动迁移所有 grid 规则中的引用。
struct SubjectManagerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    /// 稳定的草稿键：已有科目用原 id，新建科目用 draft-UUID。
    @State private var selectedId: String?
    @State private var drafts: [String: SubjectForm] = [:]
    @State private var form: SubjectForm?
    @State private var errorMessage: String?
    @State private var deleteAlert: String?
    @State private var closeAlert = false
    @State private var showingAdvanced = false

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Divider()
            HStack(spacing: 0) {
                sidebar
                Divider()
                detailPane
            }
            Divider()
            bottomBar
        }
        .frame(width: 760, height: 560)
        .onAppear {
            if selectedId == nil, let first = subjectRows.first {
                selectedId = first.id
            }
        }
        .onChange(of: selectedId) { _, newValue in
            loadForm(for: newValue)
        }
        .interactiveDismissDisabled(hasUnsavedChanges)
        .alert("无法删除科目", isPresented: deleteAlertBinding) {
            Button("好", role: .cancel) { deleteAlert = nil }
        } message: {
            Text(deleteAlert ?? "")
        }
        .alert("有未保存的科目修改", isPresented: $closeAlert) {
            Button("放弃并关闭", role: .destructive) { dismiss() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("切换科目不会丢失草稿，但关闭窗口会丢弃尚未保存的修改。")
        }
    }

    // MARK: - 布局

    private var titleBar: some View {
        HStack {
            Text("科目管理")
                .font(.title3.bold())
            Spacer()
            if hasUnsavedChanges {
                Text("有未保存修改")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
            Text("\(subjectRows.count) 个科目")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: $selectedId) {
                ForEach(subjectRows) { row in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color(hex: row.color))
                            .frame(width: 10, height: 10)
                        Text(row.name)
                            .lineLimit(1)
                        if row.isDirty {
                            Circle()
                                .fill(.orange)
                                .frame(width: 5, height: 5)
                        }
                        Spacer(minLength: 4)
                        Text("\(row.referenceCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .tag(row.id)
                    .contentShape(Rectangle())
                }
            }
            .listStyle(.sidebar)

            HStack(spacing: 4) {
                Button {
                    createNew()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("新建科目")

                Button {
                    deleteSelected()
                } label: {
                    Image(systemName: "minus")
                }
                .buttonStyle(.borderless)
                .disabled(selectedId == nil)
                .help("删除选中的科目")

                Spacer()
            }
            .padding(8)
        }
        .frame(width: 230)
    }

    @ViewBuilder
    private var detailPane: some View {
        if form != nil {
            VStack(alignment: .leading, spacing: 0) {
                Form {
                    Section("基本信息") {
                        TextField("名称", text: stringBinding(\.name))
                        TextField("简称", text: stringBinding(\.shortName),
                                  prompt: Text("留空时自动缩写"))
                        TextField("教师", text: stringBinding(\.teacher))
                        TextField("默认教室", text: stringBinding(\.location))
                        ColorPicker("颜色", selection: colorBinding, supportsOpacity: false)
                    }

                    Section("标识") {
                        if !isCreating {
                            LabeledContent("引用") {
                                Text("\(referenceCount) 条规则")
                                    .foregroundStyle(.secondary)
                            }
                        }

                        VStack(alignment: .leading, spacing: 0) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    showingAdvanced.toggle()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Text("高级设置")
                                        .font(.callout)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                        .rotationEffect(.degrees(showingAdvanced ? 90 : 0))
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if showingAdvanced {
                                HStack(spacing: 12) {
                                    Text("科目 id")
                                    Spacer(minLength: 12)
                                    TextField("", text: idBinding)
                                        .textFieldStyle(.plain)
                                        .multilineTextAlignment(.trailing)
                                        .monospaced()
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 14)
                                .background(.quaternary.opacity(0.35),
                                            in: RoundedRectangle(cornerRadius: 6))
                                .padding(.horizontal, 8)
                                .padding(.bottom, 8)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            if let idProblem, !showingAdvanced {
                                Text(idProblem)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .padding(.bottom, 6)
                            }
                        }
                    }
                }
                .formStyle(.grouped)

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ContentUnavailableView("未选择科目", systemImage: "square.stack.3d.up",
                                   description: Text("从左侧选择科目，或点击 + 新建科目。"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if form != nil && !isCreating {
                Button(role: .destructive) {
                    deleteSelected()
                } label: {
                    Label("删除科目", systemImage: "trash")
                }
                .disabled(selectedId == nil)
            }
            Spacer()
            Button("关闭") { requestClose() }
                .keyboardShortcut(.cancelAction)
            Button("保存") { saveAll() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
        }
        .padding(16)
    }

    // MARK: - 数据

    private struct SubjectRow: Identifiable {
        /// 稳定的草稿键，不随 id 改名而变化。
        let id: String
        let name: String
        let color: String
        let referenceCount: Int
        let isDirty: Bool
    }

    private struct SubjectForm {
        var id: String
        var name: String
        var shortName: String
        var teacher: String
        var location: String
        var colorHex: String

        static func blank(id: String) -> SubjectForm {
            SubjectForm(id: id, name: "", shortName: "", teacher: "", location: "",
                        colorHex: "#8E8E93")
        }

        init(id: String, name: String, shortName: String, teacher: String, location: String,
             colorHex: String) {
            self.id = id
            self.name = name
            self.shortName = shortName
            self.teacher = teacher
            self.location = location
            self.colorHex = colorHex
        }

        init(id: String, subject: Schedule.Subject) {
            self.init(id: id,
                      name: subject.name,
                      shortName: subject.shortName ?? "",
                      teacher: subject.teacher ?? "",
                      location: subject.location ?? "",
                      colorHex: subject.color)
        }

        var subjectValue: Schedule.Subject {
            Schedule.Subject(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                color: colorHex,
                teacher: teacher.nilIfBlank,
                location: location.nilIfBlank,
                shortName: shortName.nilIfBlank
            )
        }

        func matches(_ subject: Schedule.Subject?) -> Bool {
            guard let subject else { return false }
            return name.trimmingCharacters(in: .whitespacesAndNewlines) == subject.name
                && colorHex == subject.color
                && shortName.nilIfBlank == subject.shortName
                && teacher.nilIfBlank == subject.teacher
                && location.nilIfBlank == subject.location
        }
    }

    private var subjectRows: [SubjectRow] {
        let modelSubjects = model.schedule?.subjects ?? [:]
        let keys = Set(modelSubjects.keys).union(drafts.keys)
        return keys.map { key in
            let subject = modelSubjects[key]
            let draft = drafts[key]
            let display = draft ?? subject.map { SubjectForm(id: key, subject: $0) }
            let name = display?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let dirty: Bool
            if let draft {
                dirty = draft.id != key || !draft.matches(subject)
            } else {
                dirty = false
            }
            return SubjectRow(
                id: key,
                name: name.isEmpty ? "新科目" : name,
                color: display?.colorHex ?? "#8E8E93",
                referenceCount: subject == nil ? 0 : model.referenceCount(forSubject: key),
                isDirty: dirty
            )
        }
        .sorted { lhs, rhs in
            let result = lhs.name.localizedStandardCompare(rhs.name)
            return result == .orderedSame ? lhs.id < rhs.id : result == .orderedAscending
        }
    }

    private var isCreating: Bool {
        guard let selectedId else { return false }
        return model.schedule?.subjects[selectedId] == nil
    }

    private var referenceCount: Int {
        guard let selectedId, !isCreating else { return 0 }
        return model.referenceCount(forSubject: selectedId)
    }

    /// 草稿键 -> 保存后的最终科目 id。
    private var finalIds: [String: String] {
        let modelSubjects = model.schedule?.subjects ?? [:]
        var result: [String: String] = [:]
        for key in modelSubjects.keys where drafts[key] == nil {
            result[key] = key
        }
        for (key, draft) in drafts {
            result[key] = draft.id.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return result
    }

    private var idProblem: String? {
        guard let form else { return nil }
        let id = form.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return "科目 id 不能为空" }
        let others = finalIds.filter { $0.key != selectedId }.map(\.value)
        if others.contains(id) { return "科目 id 已存在" }
        return nil
    }

    private var hasUnsavedChanges: Bool {
        let modelSubjects = model.schedule?.subjects ?? [:]
        return drafts.contains { key, draft in
            guard let subject = modelSubjects[key] else { return true }
            return draft.id != key || !draft.matches(subject)
        }
    }

    private var allDraftsValid: Bool {
        let ids = finalIds.values
        guard !ids.contains(where: { $0.isEmpty }) else { return false }
        guard Set(ids).count == ids.count else { return false }
        return drafts.values.allSatisfy {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var canSave: Bool {
        hasUnsavedChanges && allDraftsValid && idProblem == nil
    }

    private func stringBinding(_ keyPath: WritableKeyPath<SubjectForm, String>) -> Binding<String> {
        Binding(
            get: { form?[keyPath: keyPath] ?? "" },
            set: { value in
                guard let selectedId, var current = form else { return }
                current[keyPath: keyPath] = value
                form = current
                drafts[selectedId] = current
            }
        )
    }

    private var idBinding: Binding<String> {
        Binding(
            get: { form?.id ?? "" },
            set: { value in
                guard let selectedId, var current = form else { return }
                current.id = value
                form = current
                drafts[selectedId] = current
            }
        )
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: form?.colorHex ?? "#8E8E93") },
            set: { newValue in
                guard let selectedId, var current = form else { return }
                current.colorHex = newValue.hexString
                form = current
                drafts[selectedId] = current
            }
        )
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { deleteAlert != nil },
            set: { if !$0 { deleteAlert = nil } }
        )
    }

    // MARK: - 动作

    private func loadForm(for key: String?) {
        errorMessage = nil
        guard let key else {
            form = nil
            return
        }
        if let draft = drafts[key] {
            form = draft
        } else if let subject = model.schedule?.subjects[key] {
            form = SubjectForm(id: key, subject: subject)
        } else {
            form = nil
        }
    }

    private func createNew() {
        let key = "draft-\(UUID().uuidString)"
        let blank = SubjectForm.blank(id: generateSubjectId())
        drafts[key] = blank
        form = blank
        selectedId = key
        errorMessage = nil
    }

    private func generateSubjectId() -> String {
        let existing = Set(finalIds.values)
        var index = 1
        while existing.contains("subject-\(index)") {
            index += 1
        }
        return "subject-\(index)"
    }

    private func saveAll() {
        guard canSave, let schedule = model.schedule else { return }

        let changes = drafts.map { key, draft in
            SubjectChange(
                originalId: schedule.subjects[key] == nil ? nil : key,
                newId: draft.id.trimmingCharacters(in: .whitespacesAndNewlines),
                subject: draft.subjectValue
            )
        }
        let selectedNewId = selectedId.flatMap {
            drafts[$0]?.id.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        do {
            try model.applySubjectChanges(changes)
            drafts.removeAll()
            if let selectedNewId, model.schedule?.subjects[selectedNewId] != nil {
                selectedId = selectedNewId
            } else {
                selectedId = subjectRows.first?.id
            }
            loadForm(for: selectedId)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSelected() {
        guard let key = selectedId else { return }
        if model.schedule?.subjects[key] != nil {
            do {
                try model.deleteSubject(id: key)
            } catch ScheduleEditError.subjectInUse(_, let count) {
                deleteAlert = "该科目仍被 \(count) 条课表规则引用，无法删除。\n"
                    + "请先在课表中修改这些规则。"
                return
            } catch {
                deleteAlert = error.localizedDescription
                return
            }
        }
        drafts.removeValue(forKey: key)
        selectedId = subjectRows.first?.id
        errorMessage = nil
    }

    private func requestClose() {
        if hasUnsavedChanges {
            closeAlert = true
        } else {
            dismiss()
        }
    }
}
