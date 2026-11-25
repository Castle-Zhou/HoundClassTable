import Foundation
import HoundCore
import SwiftUI

/// 科目管理 sheet：左侧按名称排序的科目列表，右侧编辑表单。
struct SubjectManagerView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedId: String?
    @State private var form: SubjectForm?
    @State private var isCreating = false
    @State private var errorMessage: String?
    @State private var deleteAlert: String?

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
            // 新建态下 selection 被清空时不打断草稿；选中已有科目则退出新建态。
            guard !isCreating || newValue != nil else { return }
            isCreating = false
            loadForm(for: newValue)
        }
        .alert("无法删除科目", isPresented: deleteAlertBinding) {
            Button("好", role: .cancel) { deleteAlert = nil }
        } message: {
            Text(deleteAlert ?? "")
        }
    }

    // MARK: - 布局

    private var titleBar: some View {
        HStack {
            Text("科目管理")
                .font(.title3.bold())
            Spacer()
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
                .disabled(selectedId == nil || isCreating)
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
                        TextField("名称", text: formBinding.name)
                        TextField("教师", text: formBinding.teacher)
                        TextField("默认教室", text: formBinding.location)
                        ColorPicker("颜色", selection: colorBinding, supportsOpacity: false)
                    }

                    Section("标识") {
                        if isCreating {
                            TextField("科目 id", text: formBinding.id)
                                .monospaced()
                            if let idProblem {
                                Text(idProblem)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        } else {
                            LabeledContent("科目 id") {
                                Text(form?.id ?? "")
                                    .monospaced()
                            }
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
            Button("关闭") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("保存") { save() }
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
    }

    private var subjectRows: [SubjectRow] {
        (model.schedule?.subjects ?? [:])
            .map { id, subject in
                SubjectRow(id: id, name: subject.name, color: subject.color,
                           referenceCount: model.referenceCount(forSubject: id))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var referenceCount: Int {
        guard let id = form?.id, !isCreating else { return 0 }
        return model.referenceCount(forSubject: id)
    }

    private var formBinding: Binding<SubjectForm> {
        Binding(
            get: { form ?? .blank(id: "") },
            set: { form = $0 }
        )
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: form?.colorHex ?? "#8E8E93") },
            set: { form?.colorHex = $0.hexString }
        )
    }

    private var canSave: Bool {
        guard let form else { return false }
        return !form.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && idProblem == nil
    }

    /// 新建时检查 id 是否可用；编辑已有科目时 id 不允许修改。
    private var idProblem: String? {
        guard isCreating, let form else { return nil }
        let id = form.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if id.isEmpty { return "科目 id 不能为空" }
        if model.schedule?.subjects[id] != nil { return "科目 id 已存在" }
        return nil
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
        guard let id, let subject = model.schedule?.subjects[id] else {
            form = nil
            return
        }
        form = SubjectForm(id: id, name: subject.name, teacher: subject.teacher ?? "",
                           location: subject.location ?? "", colorHex: subject.color)
    }

    private func createNew() {
        isCreating = true
        selectedId = nil
        form = .blank(id: generateSubjectId())
        errorMessage = nil
    }

    private func generateSubjectId() -> String {
        let existing = Set((model.schedule?.subjects ?? [:]).keys)
        var index = 1
        while existing.contains("subject-\(index)") {
            index += 1
        }
        return "subject-\(index)"
    }

    private func save() {
        guard let current = form else { return }
        let id = current.id.trimmingCharacters(in: .whitespacesAndNewlines)
        if current.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = "科目名称不能为空"
            return
        }
        if let idProblem {
            errorMessage = idProblem
            return
        }

        let subject = Schedule.Subject(
            name: current.name.trimmingCharacters(in: .whitespacesAndNewlines),
            color: current.colorHex,
            teacher: current.teacher.nilIfBlank,
            location: current.location.nilIfBlank
        )
        do {
            try model.upsertSubject(id: id, subject: subject)
            var saved = current
            saved.id = id
            form = saved
            isCreating = false
            selectedId = id
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteSelected() {
        guard let id = selectedId else { return }
        do {
            try model.deleteSubject(id: id)
            selectedId = nil
            form = nil
            errorMessage = nil
        } catch ScheduleEditError.subjectInUse(_, let count) {
            deleteAlert = "该科目仍被 \(count) 条课表规则引用，无法删除。\n"
                + "请先在课表中修改这些规则。"
        } catch {
            deleteAlert = error.localizedDescription
        }
    }
}
