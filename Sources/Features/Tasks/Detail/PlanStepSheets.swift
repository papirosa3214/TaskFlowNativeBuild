import SwiftUI
import UIKit

/// Роль в выборе исполнителя шага.
struct PlanRoleOption: Identifiable, Hashable {
    let key: String
    let title: String
    var id: String { key }
}

/// Новый шаг или правка неначатого: роль, что сдать, задание, после каких
/// шагов начинать (и, для нового, каких ещё не начатых шагов он раньше).
struct PlanStepEditorSheet: View {
    enum Mode: Equatable {
        case add
        case edit(ApiCollaborationPlanNode)
    }

    let mode: Mode
    let plan: ApiCollaborationPlan
    let roles: [PlanRoleOption]
    /// Шаги, которые ещё не начаты, — только перед ними можно вставить новый.
    let pendingSlots: Set<String>
    let roleTitle: (String) -> String
    /// `nil` — сохранено; строка — причина, почему форма остаётся открытой.
    let onSave: (ApiPlanOp) async -> String?
    /// Куда новый этап поставил плюс на полотне «Координации».
    var preset: CoordinationBoard.StepPreset? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var roleKey = ""
    @State private var expectedResult = ""
    @State private var instructions = ""
    @State private var after: Set<String> = []
    @State private var before: Set<String> = []
    @State private var isSaving = false
    @State private var saveError: String?

    private var editedSlot: String? {
        if case .edit(let node) = mode { return node.slotKey }
        return nil
    }

    private var otherNodes: [ApiCollaborationPlanNode] {
        plan.nodes.filter { $0.slotKey != editedSlot && !$0.isSkipped }
    }

    private var canSave: Bool {
        !roleKey.isEmpty && !expectedResult.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if let saveError {
                    Section {
                        TFErrorBanner(saveError, variant: .block)
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    TextField("Что сделать", text: $expectedResult, axis: .vertical)
                        .tfText(.input)
                        .lineLimit(2...5)
                        .accessibilityIdentifier("plan-step-expected")
                    TextField("Инструкции (необязательно)", text: $instructions, axis: .vertical)
                        .tfText(.input)
                        .lineLimit(2...8)
                    Picker("Исполнитель", selection: $roleKey) {
                        ForEach(roles) { role in
                            Text(role.title).tag(role.key)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Color.tfSub)
                    .accessibilityIdentifier("plan-step-role")
                }
                .listRowBackground(Color.tfFieldDark)
                if !otherNodes.isEmpty {
                    Section {
                        ForEach(otherNodes) { node in
                            HStack {
                                stepLabel(node)
                                Spacer()
                                TFToggle(isOn: binding(node.slotKey, in: $after))
                                    .accessibilityLabel("Начать после: \(stepActionTitle(node))")
                                    .accessibilityIdentifier("plan-step-after.\(node.slotKey)")
                            }
                        }
                    } header: {
                        Text("Начать после")
                    } footer: {
                        Text("Ничего не выбрано — этап начнётся сразу, параллельно остальным.")
                            .foregroundStyle(Color.tfSub)
                    }
                    .listRowBackground(Color.tfFieldDark)
                }
                if mode == .add {
                    let candidates = otherNodes.filter { pendingSlots.contains($0.slotKey) && !after.contains($0.slotKey) }
                    if !candidates.isEmpty {
                        Section {
                            ForEach(candidates) { node in
                                HStack {
                                    stepLabel(node)
                                    Spacer()
                                    TFToggle(isOn: binding(node.slotKey, in: $before))
                                        .accessibilityLabel("Раньше этапа: \(stepActionTitle(node))")
                                        .accessibilityIdentifier("plan-step-before.\(node.slotKey)")
                                }
                            }
                        } header: {
                            Text("Раньше шагов")
                        } footer: {
                            Text("Эти этапы дождутся нового.")
                            .foregroundStyle(Color.tfSub)
                        }
                        .listRowBackground(Color.tfFieldDark)
                    }
                }
            }
            .tfScreenBackground()
            .navigationTitle(mode == .add ? "Новый этап" : "Этап рабочего процесса")
            .navigationBarTitleDisplayMode(.inline)
            .tint(Color.tfText)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }
                        .disabled(!canSave || isSaving)
                        .accessibilityIdentifier("plan-step-save")
                }
            }
            .onAppear(perform: fill)
        }
    }

    /// Строка этапа в списке мест графа — по действию этапа, а не по роли.
    private func stepActionTitle(_ node: ApiCollaborationPlanNode) -> String {
        let expected = node.expectedResult.trimmingCharacters(in: .whitespacesAndNewlines)
        if !expected.isEmpty { return expected }
        let task = node.instructions?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !task.isEmpty { return task }
        return "Этап"
    }

    private func stepLabel(_ node: ApiCollaborationPlanNode) -> some View {
        Text(stepActionTitle(node))
            .tfText(.body)
            .foregroundStyle(Color.tfText)
            .lineLimit(2)
    }

    private func binding(_ slot: String, in set: Binding<Set<String>>) -> Binding<Bool> {
        Binding(
            get: { set.wrappedValue.contains(slot) },
            set: { on in
                if on { set.wrappedValue.insert(slot) } else { set.wrappedValue.remove(slot) }
            }
        )
    }

    private func fill() {
        switch mode {
        case .add:
            roleKey = preset?.roleKey ?? roles.first?.key ?? ""
            after = Set(preset?.after ?? [])
            before = Set(preset?.before ?? [])
        case .edit(let node):
            roleKey = node.roleKey
            expectedResult = node.expectedResult
            instructions = node.instructions ?? ""
            after = Set(plan.edges.filter { $0.toSlotKey == node.slotKey }.map(\.fromSlotKey))
        }
    }

    private func save() async {
        guard canSave, !isSaving else { return }
        isSaving = true
        saveError = nil
        defer { isSaving = false }
        let expected = expectedResult.trimmingCharacters(in: .whitespacesAndNewlines)
        let task = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let orderedAfter = plan.nodes.map(\.slotKey).filter { after.contains($0) }
        let op: ApiPlanOp
        switch mode {
        case .add:
            op = ApiPlanOp(op: "add_step", roleKey: roleKey, expectedResult: expected,
                           instructions: task.isEmpty ? nil : task, after: orderedAfter,
                           before: plan.nodes.map(\.slotKey).filter { before.contains($0) })
        case .edit(let node):
            op = ApiPlanOp(op: "update_step", slotKey: node.slotKey, roleKey: roleKey, expectedResult: expected,
                           instructions: task, after: orderedAfter)
        }
        if let error = await onSave(op) {
            saveError = error
        } else {
            dismiss()
        }
    }
}
