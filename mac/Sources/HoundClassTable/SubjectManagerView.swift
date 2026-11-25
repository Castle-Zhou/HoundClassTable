import Foundation
import HoundCore
import SwiftUI

/// 科目管理 sheet：左侧按名称排序的科目列表，右侧编辑表单。
/// 每个科目的修改先保留在本地草稿中，切换科目不会丢失；点“保存”时统一提交。
struct SubjectManagerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedId: String?
    @State private var drafts: [String: SubjectForm] = [:]
    @State private var form: SubjectForm?
    @State private var errorMessage: String?
    @State private var deleteAlert: String?
    @State private var closeAlert = false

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
        .frame(width: 720, height: 480)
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
                        TextField("教师", text: stringBinding(\.teacher))
                        TextField("默认教室", text: stringBinding(\.location))
                        ColorPicker("颜色", selection: colorBinding, supportsOpacity: false)
                    }

                    Section("标识") {
                        LabeledContent("科目 id") {
                            Text(form?.id ?? "")
                                .monospaced()
                        }
                        if !isCreating {
                            LabeledContent("引用") {
                                Text("\(referenceCount) 条规则")
                                    .foregroundStyle(.secondary)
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
        let id: String
        let name: String
        let color: String
        let referenceCount: Int
        let isDirty: Bool
    }

    private struct SubjectForm {
        var id: String
        var name: String
        var teacher: String
        var location: String
        var colorHex: String

        static func blank(id: String) -> SubjectForm {
            SubjectForm(id: id, name: "", teacher: "", location: "", colorHex: "#8E8E93")
        }

        init(id: String, name: String, teacher: String, location: String, colorHex: String) {
            self.id = id
            self.name = name
            self.teacher = teacher
            self.location = location
            self.colorHex = colorHex
        }

        init(id: String, subject: Schedule.Subject) {
            self.init(id: id,
                      name: subject.name,
                      teacher: subject.teacher ?? "",
                      location: subject.location ?? "",
                      colorHex: subject.color)
        }

        var subjectValue: Schedule.Subject {
            Schedule.Subject(
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                color: colorHex,
                teacher: teacher.nilIfBlank,
                location: location.nilIfBlank
            )
        }

        func matches(_ subject: Schedule.Subject?) -> Bool {
            guard let subject else { return false }
            return name.trimmingCharacters(in: .whitespacesAndNewlines) == subject.name
                && colorHex == subject.color
                && teacher.nilIfBlank == subject.teacher
                && location.nilIfBlank == subject.location
        }
    }

    private var subjectRows: [SubjectRow] {
        let modelSubjects = model.schedule?.subjects ?? [:]
        let ids = Set(modelSubjects.keys).union(drafts.keys)
        return ids.map { id in
            let subject = modelSubjects[id]
            let draft = drafts[id]
            let display = draft ?? subject.map { SubjectForm(id: id, subject: $0) }
            let dirty = draft.map { !$0.matches(subject) } ?? false
            return SubjectRow(
                id: id,
                name: display?.name.isEmpty == false ? display!.name : "新科目",
                color: display?.colorHex ?? "#8E8E93",
                referenceCount: subject == nil ? 0 : model.referenceCount(forSubject: id),
                isDirty: dirty
            )
        }
        .sorted { lhs, rhs in
            let result = lhs.name.localizedStandardCompare(rhs.name)
            return result == .orderedSame ? lhs.id < rhs.id : result == .orderedAscending
        }
    }

    private var isCreating: Bool {
        guard let id = form?.id else { return false }
        return model.schedule?.subjects[id] == nil
    }

    private var referenceCount: Int {
        guard let id = form?.id, !isCreating else { return 0 }
        return model.referenceCount(forSubject: id)
    }

    private var hasUnsavedChanges: Bool {
        let modelSubjects = model.schedule?.subjects ?? [:]
        return drafts.contains { id, draft in
            guard let subject = modelSubjects[id] else { return true }
            return !draft.matches(subject)
        }
    }

    private var canSave: Bool {
        guard hasUnsavedChanges else { return false }
        return drafts.values.allSatisfy {
            !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func stringBinding(_ keyPath: WritableKeyPath<SubjectForm, String>) -> Binding<String> {
        Binding(
            get: { form?[keyPath: keyPath] ?? "" },
            set: { value in
                guard var current = form else { return }
                current[keyPath: keyPath] = value
                form = current
                drafts[current.id] = current
            }
        )
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: form?.colorHex ?? "#8E8E93") },
            set: { newValue in
                guard var current = form else { return }
                current.colorHex = newValue.hexString
                form = current
                drafts[current.id] = current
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

    private func loadForm(for id: String?) {
        errorMessage = nil
        guard let id else {
            form = nil
            return
        }
        if let draft = drafts[id] {
            form = draft
        } else if let subject = model.schedule?.subjects[id] {
            form = SubjectForm(id: id, subject: subject)
        } else {
            form = nil
        }
    }

    private func createNew() {
        let id = generateSubjectId()
        let blank = SubjectForm.blank(id: id)
        drafts[id] = blank
        form = blank
        selectedId = id
        errorMessage = nil
    }

    private func generateSubjectId() -> String {
        let existing = Set((model.schedule?.subjects ?? [:]).keys).union(drafts.keys)
        var index = 1
        while existing.contains("subject-\(index)") {
            index += 1
        }
        return "subject-\(index)"
    }

    private func saveAll() {
        guard let schedule = model.schedule else {
            errorMessage = "课表尚未加载"
            return
        }
        guard canSave else { return }

        let original = schedule.subjects
        for (id, draft) in drafts.sorted(by: { $0.key < $1.key }) {
            if let subject = original[id], draft.matches(subject) { continue }
            do {
                try model.upsertSubject(id: id, subject: draft.subjectValue)
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }

        drafts.removeAll()
        loadForm(for: selectedId)
        errorMessage = nil
    }

    private func deleteSelected() {
        guard let id = selectedId else { return }
        // 尚未保存的新科目只删草稿，不触碰模型。
        if model.schedule?.subjects[id] == nil {
            drafts.removeValue(forKey: id)
            selectedId = subjectRows.first?.id
            return
        }
        do {
            try model.deleteSubject(id: id)
            drafts.removeValue(forKey: id)
            selectedId = subjectRows.first?.id
            errorMessage = nil
        } catch ScheduleEditError.subjectInUse(_, let count) {
            deleteAlert = "该科目仍被 \(count) 条课表规则引用，无法删除。\n"
                + "请先在课表中修改这些规则。"
        } catch {
            deleteAlert = error.localizedDescription
        }
    }

    private func requestClose() {
        if hasUnsavedChanges {
            closeAlert = true
        } else {
            dismiss()
        }
    }
}
