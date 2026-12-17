import SwiftUI
import UIKit

/// Роль в выборе исполнителя шага.
struct PlanRoleOption: Identifiable, Hashable {
    let key: String
    let title: String
    var id: String { key }
}

/// Шаг живого плана глазами владельца (01.10.2026): что делает роль, чего
/// ждёт, кто и зачем добавил шаг, и — пока шаг не начат — правка,
/// пропуск, удаление. Сданный и идущий шаг только читается: это история.
/// Точечное действие владельца над одним шагом плана.
enum PlanStepControl: String, Identifiable {
    case run, cancel, reset
    var id: String { rawValue }
}

struct PlanStepDetailSheet: View {
    let node: ApiCollaborationPlanNode
    var assignments: [ApiCollaborationPlanNode] = []
    var onSelectAssignment: (String) -> Void = { _ in }
    let plan: ApiCollaborationPlan
    let subtask: ApiSubtask?
    let roleTitle: (String) -> String
    let stateLabel: String
    let isEditable: Bool
    let onEdit: () -> Void
    let onSkip: (String) -> Void
    let onRemove: () -> Void
    /// Точечные действия по шагу; nil — действий нет (не владелец или шаг
    /// ещё не заведён подзадачей).
    var onControl: ((PlanStepControl) -> Void)? = nil
    /// Перенести шаг родителя ветки в подготовку (до дочерних) или в итог
    /// (после них); nil — у шага группы нет.
    var onSetPhase: ((String) -> Void)? = nil
    /// Вернуть сданную работу роли с замечанием владельца; nil — нельзя.
    var onRework: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var isSkipPromptOpen = false
    @State private var skipReason = ""
    @State private var isLiveExpanded = false
    @State private var isRemoveConfirmOpen = false
    @State private var pendingControl: PlanStepControl?
    @State private var isReworkPromptOpen = false
    @State private var reworkRemark = ""
    @State private var copiedResult = false
    @State private var isPreviousResultExpanded = false
    /// Модель, на которой работала роль в этом шаге: «MiniMax-M3.1-Flash ·
    /// minimax». Пусто — сервер не знает.
    @State private var modelLine: String? = nil

    private var disclosureKey: String { "task.slot.\(node.taskId ?? plan.taskId).\(node.sourceSlotKey ?? node.slotKey)" }

    init(node: ApiCollaborationPlanNode, assignments: [ApiCollaborationPlanNode] = [],
         onSelectAssignment: @escaping (String) -> Void = { _ in }, plan: ApiCollaborationPlan,
         subtask: ApiSubtask?, roleTitle: @escaping (String) -> String, stateLabel: String,
         isEditable: Bool, onEdit: @escaping () -> Void, onSkip: @escaping (String) -> Void,
         onRemove: @escaping () -> Void, onControl: ((PlanStepControl) -> Void)? = nil,
         onSetPhase: ((String) -> Void)? = nil, onRework: ((String) -> Void)? = nil) {
        self.node = node; self.assignments = assignments; self.onSelectAssignment = onSelectAssignment
        self.plan = plan; self.subtask = subtask; self.roleTitle = roleTitle; self.stateLabel = stateLabel
        self.isEditable = isEditable; self.onEdit = onEdit; self.onSkip = onSkip; self.onRemove = onRemove
        self.onControl = onControl
        self.onSetPhase = onSetPhase
        self.onRework = onRework
        let key = "task.slot.\(node.taskId ?? plan.taskId).\(node.sourceSlotKey ?? node.slotKey)"
        _isLiveExpanded = State(initialValue: TaskCardDisclosureState.flag(key + ".live", default: false))
        _isPreviousResultExpanded = State(initialValue: TaskCardDisclosureState.flag(key + ".previous", default: false))
    }

    private var predecessors: [String] {
        plan.edges.filter { $0.toSlotKey == node.slotKey }.map(\.fromSlotKey)
    }

    /// Модель, на которой реально работала роль в этом шаге.
    ///
    /// Владелец спрашивает об этом прямо: «на какой модели работает та или
    /// иная роль в конкретном слоте». Берём из журнала действий — там модель
    /// фактическая, с учётом переключения на запасную.
    private func loadModelLine() async {
        let taskID = node.taskId ?? plan.taskId
        let subtaskID = node.sourceSubtaskId ?? subtask?.id
        guard let activity = try? await APIClient().taskActivity(taskId: taskID).forSubtask(subtaskID),
              let model = activity.stats?.model, !model.isEmpty
        else { return }
        let line = activity.stats?.provider.map { "\(model) · \($0)" } ?? model
        await MainActor.run { modelLine = line }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Роль") {
                        Text(roleTitle(node.roleKey)).foregroundStyle(Color.tfSub)
                    }
                    // На какой модели работает роль в этом шаге — ответ
                    // владельцу нужен сразу, без раскрытия хода: модель
                    // фактическая (фолбэк мог переключиться на другую).
                    if let modelLine {
                        LabeledContent("Модель") {
                            Text(modelLine).foregroundStyle(Color.tfSub)
                        }
                        .accessibilityIdentifier("plan-step-model")
                    }
                    // Ожидающий шаг не стоит молча: от кого и какой результат ему нужен.
                    ForEach(node.waitingFor ?? [], id: \.fromSlotKey) { waiting in
                        let author = plan.nodes.first { $0.slotKey == waiting.fromSlotKey }.map { roleTitle($0.roleKey) } ?? waiting.fromSlotKey
                        Text("Ждёт: \(author) — \(waiting.reason)\(waiting.artifactKey.map { " («\($0)»)" } ?? "")")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfOrange)
                    }
                    // Окно хода доступно в ЛЮБОМ состоянии (владелец
                    // 02.11.2026). Раньше группу раскрытия показывали только
                    // когда шаг «В работе», и у заблокированного шага
                    // «Состояние» было просто текстом: историю — что роль
                    // делала, какие команды исполнила и на чём встала —
                    // открыть было нельзя, а вопрос «почему оно падает»
                    // оставался без ответа.
                    //
                    // Данные берутся те же: живой ход по сокету/снимку, а
                    // если его уже нет — лента действий с сервера (что роль
                    // делала до остановки).
                    DisclosureGroup(isExpanded: Binding(get: { isLiveExpanded }, set: { value in
                        isLiveExpanded = value
                        TaskCardDisclosureState.saveFlag(value, key: disclosureKey + ".live")
                    })) {
                        if isLiveExpanded {
                            ScrollView(.vertical) {
                                TaskLiveActivityView(taskID: node.taskId ?? plan.taskId, subtaskID: node.sourceSubtaskId ?? subtask?.id)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(height: UIScreen.main.bounds.height * 0.5)
                            // Без defaultScrollAnchor(.bottom): привязка к низу
                            // пересчитывается на каждом обновлении содержимого
                            // (живой ход идёт пачками раз в секунду), и окно
                            // уводит владельца наверх — пролистать до кнопки
                            // «Прервать» было невозможно (владелец 25.10.2026).
                            .scrollBounceBehavior(.basedOnSize)
                            .accessibilityIdentifier("plan-slot-live-window")
                            // Перевод — значком в правом нижнем углу, на
                            // строке «Работает · …», где справа пусто:
                            // отдельная строка давала отступы и черту
                            // (владелец 20.10.2026).
                            .overlay(alignment: .bottomTrailing) { RoleTranslateSwitch() }
                        }
                    } label: {
                        LabeledContent("Состояние") {
                            Text(stateLabel).foregroundStyle(Color.tfSub)
                        }
                    }
                    .accessibilityIdentifier("plan-state-live")
                    if let iteration = node.iteration, iteration > 0 {
                        LabeledContent("Круг доработки") {
                            Text("\(iteration)").foregroundStyle(Color.tfSub)
                        }
                    }
                    if assignments.count > 1 {
                        Picker("Поручение", selection: Binding(get: { node.slotKey }, set: onSelectAssignment)) {
                            ForEach(assignments) { item in
                                Text(item.taskTitle ?? item.expectedResult).tag(item.slotKey)
                            }
                        }
                    }
                }
                .listRowBackground(Color.tfFieldDark)
                Section {
                    if !assignmentLines.isEmpty {
                        detailRow("Задание", lines: assignmentLines)
                    }
                    if let expected = cleaned(node.expectedResult) {
                        detailRow("Ожидаемый результат", lines: [expected])
                    }
                    if !predecessors.isEmpty {
                        detailRow("Начнётся после", lines: predecessors.map { title(of: $0) })
                    }
                    if let origin = originLine {
                        detailRow("Откуда шаг", lines: [origin] + (cleaned(node.addedReason).map { [$0] } ?? []))
                    }
                    if let reason = cleaned(node.skipReason) {
                        detailRow("Пропущен", lines: [reason])
                    }
                }
                .listRowBackground(Color.tfFieldDark)
                if let subtaskID = node.sourceSubtaskId ?? subtask?.id {
                    Section {
                        DisclosureGroup("Рабочие этапы исполнителя") {
                            SubtaskWorkPlanView(taskID: node.taskId ?? plan.taskId, subtaskID: subtaskID)
                        }
                        .accessibilityIdentifier("plan-step.work-plan-toggle")
                    }
                    .listRowBackground(Color.tfFieldDark)
                }
                Section("Ход работы") {
                    AgentTraceView(taskID: node.taskId ?? plan.taskId, subtaskID: node.sourceSubtaskId ?? subtask?.id)
                }
                .listRowBackground(Color.tfFieldDark)
                if let result = subtask?.result, !result.isEmpty, !node.isSkipped {
                    Section {
                        HStack {
                            Text(stateLabel == "В работе" ? "Предыдущий результат" : "Результат")
                                .tfText(.meta).foregroundStyle(Color.tfSub)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = result
                                copiedResult = true
                            } label: {
                                Image(systemName: copiedResult ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(copiedResult ? "Скопировано" : "Скопировать результат")
                            .accessibilityIdentifier("plan-result-copy")
                        }
                        if stateLabel == "В работе" {
                            DisclosureGroup("Показать предыдущий результат", isExpanded: Binding(get: { isPreviousResultExpanded }, set: { value in
                                isPreviousResultExpanded = value
                                TaskCardDisclosureState.saveFlag(value, key: disclosureKey + ".previous")
                            })) {
                                TaskRoleReply(text: result).textSelection(.enabled)
                            }
                        } else {
                            TaskRoleReply(text: result).textSelection(.enabled)
                        }
                        if let receipt = node.submissionReceipt, receipt.confirmed, receipt.authority == "primary" {
                            LabeledContent("Сдача подтверждена сервером") {
                                Text(receipt.confirmedAt.map { $0 + " UTC" } ?? "")
                            }
                            .accessibilityIdentifier("plan-submission-confirmed")
                            if let artifactId = receipt.artifactId {
                                Text("Артефакт: " + artifactId).tfText(.meta).textSelection(.enabled)
                            }
                        } else if subtask?.done != true {
                            Text("Сдача основным сервером не подтверждена")
                                .accessibilityIdentifier("plan-submission-unconfirmed")
                        }
                        if let document = node.resultDocument {
                            NavigationLink {
                                NoteEditorScreen(noteID: document.id)
                            } label: {
                                Label("Отчёт о работе", systemImage: "doc.text")
                            }
                            .accessibilityIdentifier("plan-result-report")
                        }
                    }
                    .listRowBackground(Color.tfFieldDark)
                    .onChange(of: result) { copiedResult = false }
                }
                if let onControl, subtask != nil {
                    Section {
                        if stateLabel == "В работе" {
                            Button { pendingControl = .cancel } label: { Label("Прервать", systemImage: "stop.circle") }
                                .accessibilityIdentifier("plan-step-cancel")
                        }
                        Button { onControl(.run) } label: { Label("Запустить", systemImage: "play.circle") }
                            .accessibilityIdentifier("plan-step-run")
                        Button { pendingControl = .reset } label: { Label("Сбросить попытку", systemImage: "arrow.counterclockwise") }
                            .accessibilityIdentifier("plan-step-reset")
                    } footer: {
                        Text("Ручной запуск возобновляет выбранный шаг, даже после сбоя или завершения.")
                            .foregroundStyle(Color.tfSub)
                    }
                    .listRowBackground(Color.tfFieldDark)
                }
                if let onRework, subtask?.done == true, !node.isSkipped {
                    Section {
                        Button { isReworkPromptOpen = true } label: {
                            Label("Вернуть на доработку", systemImage: "arrow.uturn.backward.circle")
                        }
                        .accessibilityIdentifier("plan-step-rework")
                    } footer: {
                        Text("Роль получит новый шаг с вашим замечанием. Сданный результат остаётся в истории; шаги, которые ещё не начаты, подождут доработку.")
                            .foregroundStyle(Color.tfSub)
                    }
                    .listRowBackground(Color.tfFieldDark)
                }
                if isEditable {
                    Section {
                        Button { onEdit() } label: { Label("Изменить шаг", systemImage: "pencil") }
                            .accessibilityIdentifier("plan-step-edit")
                        if let onSetPhase {
                            let isPrep = node.branchPhase == "before"
                            Button { onSetPhase(isPrep ? "after" : "before") } label: {
                                Label(isPrep ? "Перенести в итог (после дочерних)" : "Перенести в подготовку (до дочерних)",
                                      systemImage: "arrow.up.arrow.down")
                            }
                            .accessibilityIdentifier("plan-step-phase")
                        }
                        if plan.status == "approved" || plan.branchSnapshot != nil {
                            Button { isSkipPromptOpen = true } label: { Label("Пропустить", systemImage: "forward") }
                                .accessibilityIdentifier("plan-step-skip")
                        }
                        Button(role: .destructive) { isRemoveConfirmOpen = true } label: {
                            Label("Удалить шаг", systemImage: "trash")
                        }
                        .accessibilityIdentifier("plan-step-remove")
                    } footer: {
                        Text("Шаг ещё не начат — его можно менять. Порядок сохранится: те, кто ждал этот шаг, будут ждать его предшественников.")
                            .foregroundStyle(Color.tfSub)
                    }
                    .listRowBackground(Color.tfFieldDark)
                }
            }
            .tfScreenBackground()
            .navigationTitle(roleTitle(node.roleKey))
            .navigationBarTitleDisplayMode(.inline)
            .tint(Color.tfText)
            .task(id: "\(node.taskId ?? plan.taskId):\(node.sourceSubtaskId ?? subtask?.id ?? "")") {
                await loadModelLine()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } }
            }
            .alert("Почему пропускаем?", isPresented: $isSkipPromptOpen) {
                TextField("Причина", text: $skipReason)
                Button("Пропустить") { onSkip(skipReason) }
                    .disabled(skipReason.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Пропуск виден в рабочем процессе отдельно от сдачи — причина нужна, чтобы потом было понятно, почему этап не делали.")
            }
            .confirmationDialog("Удалить шаг «\(roleTitle(node.roleKey))»?", isPresented: $isRemoveConfirmOpen, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { onRemove() }
            }
            .alert("Что доработать?", isPresented: $isReworkPromptOpen) {
                TextField("Замечание", text: $reworkRemark)
                Button("Вернуть") { onRework?(reworkRemark.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    .disabled(reworkRemark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("«\(roleTitle(node.roleKey))» получит это замечание как задание на доработку.")
            }
            .confirmationDialog(
                pendingControl == .cancel ? "Прервать шаг «\(roleTitle(node.roleKey))»?" : "Сбросить попытку шага «\(roleTitle(node.roleKey))»?",
                isPresented: Binding(get: { pendingControl != nil }, set: { if !$0 { pendingControl = nil } }),
                titleVisibility: .visible
            ) {
                Button(pendingControl == .cancel ? "Прервать" : "Сбросить", role: .destructive) {
                    if let control = pendingControl { onControl?(control) }
                    pendingControl = nil
                }
            }
        }
    }

    /// Смысловые поля сохраняются, одинаковый текст не печатается повторно.
    private var assignmentLines: [String] {
        let expected = cleaned(node.expectedResult)
        var lines: [String] = []
        for text in [node.taskTitle, node.instructions].compactMap({ cleaned($0) }) {
            if text != expected && !lines.contains(text) { lines.append(text) }
        }
        return lines
    }

    private func cleaned(_ text: String?) -> String? {
        guard let text else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private func detailRow(_ label: String, lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Text(label).tfText(.meta).foregroundStyle(Color.tfSub)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).tfText(.action).foregroundStyle(Color.tfText).textSelection(.enabled)
            }
        }
        .padding(.vertical, TFSpacing.xs)
    }

    private var originLine: String? {
        switch node.origin {
        case "role": return "Добавила роль: \(addedByTitle)"
        case "rework": return "Доработка по замечаниям: \(addedByTitle)"
        case "owner": return "Добавили вы"
        default: return nil
        }
    }

    private var addedByTitle: String {
        guard let id = node.addedBy else { return "—" }
        return id.hasPrefix("role_") ? roleTitle(String(id.dropFirst(5))) : id
    }

    private func title(of slot: String) -> String {
        guard let other = plan.nodes.first(where: { $0.slotKey == slot }) else { return slot }
        return "\(roleTitle(other.roleKey)) — \(other.expectedResult)"
    }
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
        return roleTitle(node.roleKey)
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
