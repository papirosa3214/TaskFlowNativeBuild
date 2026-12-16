import SwiftUI

/// Краткий граф совместной работы над задачей — LOCK-246, этап 10 плана
/// docs/2026-09-28-parent-child-execution-context.
///
/// Чистый SwiftUI без своих tint/background/overlay/рамок: строка живёт
/// внутри системного `Section` в `TaskFormScreen`, фон рисует список сам.
/// Рисует, только если у задачи есть УТВЕРЖДЁННЫЙ план — черновики ещё
/// ничего не запускают и путали бы владельца. У большинства задач approved
/// плана нет вовсе: тогда `body` — `EmptyView()`, как и у соседних
/// `AttemptLadderView`/`AgentOwnerActions`.
///
/// Runtime-состояние узлов — с 29.09.2026 обычные подзадачи
/// (`collaborationPlanId`/`planNodeKey`), не отдельная сущность
/// (docs/2026-09-29-role-slot-execution-integration/DESIGN.md, владелец:
/// «роли плана — это подзадачи»). У subtasks нет отдельного персистентного
/// состояния «готов к старту» (сервер стартует узел сам, как только это
/// становится верным) — «ready» здесь вычисляется на клиенте из entries
/// и edges: waiting-узел, у которого все предшественники уже done.
public struct CollaborationPlanView: View {
    let taskId: String
    /// Подзадачи карточки — она обновляет их опросом. Состояния узлов берём
    /// отсюда: своя загрузка ниже идёт один раз, и граф замирал в том виде,
    /// в каком был при открытии (владелец 01.10.2026, T05: «исследователь в
    /// работе» всю дорогу, хотя пятеро уже сдали).
    var subtasks: [ApiSubtask] = []
    var allowsPlanChanges = true
    /// Родитель прячет весь `Section` целиком, пока плана нет — иначе на
    /// 99% карточек без плана оставалась бы пустая секция с системными
    /// отступами. Обновляется по факту загрузки, не заранее.
    @Binding var hasApprovedPlan: Bool

    private let state: CollaborationPlanState
    private let reloadToken: Int
    /// Карточка, до которой сужается план ветки: на дочерней показываем её
    /// шаги из общего плана корня, а не весь граф. nil — обычный режим
    /// (родительская ветки или одиночная задача): план рисуется целиком,
    /// как и раньше.
    private let focusTaskID: String?
    /// Лимит доработок исчерпан: на графе в конце последнего захода ставится «!».
    private let limitExhausted: Bool
    private var plan: ApiCollaborationPlan? { state.plan }
    /// Черновик, ещё не утверждённый — LOCK-249. Показывается владельцу
    /// вместе с той же графовой раскладкой, что и approved — чтобы было
    /// видно, что именно утверждаешь. Сама кнопка «Утвердить» живёт не
    /// здесь, а в меню «Ещё» карточки (владелец: там уже все действия над
    /// задачей, отдельная кнопка в теле карточки — лишняя); `id` черновика
    /// пробрасывается наружу через `pendingApprovalPlanId`, родитель зовёт
    /// API и форсирует перезагрузку этой вьюхи через `.id(...)`.
    private var draftPlan: ApiCollaborationPlan? { state.draftPlan }
    private var planSubtasks: [ApiSubtask] { state.subtasks }
    private var roleTitles: [String: String] { state.roleTitles }
    private var roleOptions: [PlanRoleOption] { state.roleTitles.keys.sorted().map { PlanRoleOption(key: $0, title: graphTitle(for: $0)) } }
    /// Живой план (01.10.2026): открытый лист шага / редактора.
    @State private var sheet: PlanSheet?
    @State private var detailSubtasks: [String: [ApiSubtask]] = [:]
    @State private var isApplying = false
    @State private var errorMessage: String?

    private enum PlanSheet: Identifiable {
        case detail(planID: String, slot: String)
        case add(planID: String)
        case edit(planID: String, slot: String)

        var id: String {
            switch self {
            case .detail(let plan, let slot): "detail-\(plan)-\(slot)"
            case .add(let plan): "add-\(plan)"
            case .edit(let plan, let slot): "edit-\(plan)-\(slot)"
            }
        }
    }

    @Binding var pendingApprovalPlanId: String?
    @Binding var pendingBranchSnapshot: String?

    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SessionStore.self) private var session
    private var isOwner: Bool { session.currentUser?.role == .owner }

    private let api = APIClient()

    public init(taskId: String, focusTaskID: String? = nil, limitExhausted: Bool = false, state: CollaborationPlanState? = nil, reloadToken: Int = 0, subtasks: [ApiSubtask] = [], allowsPlanChanges: Bool = true, hasApprovedPlan: Binding<Bool>, pendingApprovalPlanId: Binding<String?>, pendingBranchSnapshot: Binding<String?> = .constant(nil)) {
        self.taskId = taskId
        self.focusTaskID = focusTaskID
        self.limitExhausted = limitExhausted
        self.state = state ?? CollaborationPlanState()
        self.reloadToken = reloadToken
        self.subtasks = subtasks
        self.allowsPlanChanges = allowsPlanChanges
        self._hasApprovedPlan = hasApprovedPlan
        self._pendingApprovalPlanId = pendingApprovalPlanId
        self._pendingBranchSnapshot = pendingBranchSnapshot
    }


    public var body: some View {
        // Пока plan == nil, тело ниже пустое — List не шлёт onAppear
        // пустой ячейке вовсе (проверено на устройстве 28.09.2026). Якорь
        // нулевого размера всегда присутствует в дереве, поэтому lifecycle
        // гарантированно срабатывает.
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(width: 0, height: 0)
            if let draftPlan, isOwner {
                draftSection(draftPlan)
            }
            if let plan, showsGraph(plan) {
                content(for: plan)
            }
        }
        .task(id: "\(taskId):\(reloadToken):\(scenePhase):\(realtime.revision(for: taskId))") {
            guard scenePhase == .active else { return }
            await load(force: false)
        }
        .onChange(of: subtasks.map { "\($0.id):\($0.done):\($0.agentState?.rawValue ?? "")" }.joined(separator: "|")) { _, _ in
            Task { await load() }
        }
        .tfSheet(item: $sheet) { sheet in
            sheetView(sheet)
        }
        .alert("План не изменён", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Понятно", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: - Живой план: листы и правки

    @ViewBuilder
    private func sheetView(_ sheet: PlanSheet) -> some View {
        switch sheet {
        case .detail(let planID, let slot):
            if let plan = planWith(planID), let node = plan.nodes.first(where: { $0.slotKey == slot }) {
                let subtask = subtaskFor(plan: plan, slot: slot)
                PlanStepDetailSheet(
                    node: node,
                    assignments: plan.branchTeam == nil ? [] : plan.nodes.filter { $0.roleKey == node.roleKey && !$0.isSkipped },
                    onSelectAssignment: { self.sheet = .detail(planID: planID, slot: $0) },
                    plan: plan,
                    subtask: subtask,
                    roleTitle: graphTitle(for:),
                    stateLabel: Self.stateLabel(node.isSkipped ? "skipped" : node.executionState ?? baseState(for: subtask, plan: plan)),
                    isEditable: isEditable(node, in: plan),
                    onEdit: { self.sheet = .edit(planID: planID, slot: slot) },
                    onSkip: { reason in
                        self.sheet = nil
                        Task { await apply(ApiPlanOp(op: "skip_step", slotKey: slot, reason: reason), to: plan) }
                    },
                    onRemove: {
                        self.sheet = nil
                        Task { await apply(ApiPlanOp(op: "remove_step", slotKey: slot), to: plan) }
                    },
                    onControl: isOwner && subtask != nil ? { control in
                        guard let subtask else { return }
                        Task { await perform(control, on: subtask) }
                    } : nil,
                    onSetPhase: isOwner && plan.branchTeam != nil && (node.taskId == nil || node.taskId == taskId) ? { phase in
                        self.sheet = nil
                        Task { await setPhase(node, phase, in: plan) }
                    } : nil,
                    onRework: isOwner && allowsPlanChanges && plan.status == "approved" ? { remark in
                        self.sheet = nil
                        Task { await rework(node, remark: remark, in: plan) }
                    } : nil
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
                .task(id: node.slotKey) {
                    if let cardID = node.taskId, let steps = try? await api.subtasks(taskId: cardID) {
                        if detailSubtasks[cardID] != steps { detailSubtasks[cardID] = steps }
                    }
                }
            }
        case .add(let planID):
            if let plan = planWith(planID) {
                editor(.add, plan: plan)
            }
        case .edit(let planID, let slot):
            if let plan = planWith(planID), let node = plan.nodes.first(where: { $0.slotKey == slot }) {
                editor(.edit(node), plan: plan)
            }
        }
    }

    private func editor(_ mode: PlanStepEditorSheet.Mode, plan: ApiCollaborationPlan) -> some View {
        let editorPlan: ApiCollaborationPlan
        if case .edit(let node) = mode, plan.branchSnapshot != nil {
            let local = plan.nodes.filter { $0.sourcePlanId == node.sourcePlanId }
            let keys = Set(local.map(\.slotKey))
            editorPlan = ApiCollaborationPlan(id: plan.id, taskId: plan.taskId, revision: plan.revision,
                status: plan.status, profile: plan.profile, rationale: plan.rationale, nodes: local,
                edges: plan.edges.filter { keys.contains($0.fromSlotKey) && keys.contains($0.toSlotKey) },
                version: plan.version, pendingProposals: plan.pendingProposals,
                branchSnapshot: plan.branchSnapshot, branchRootTaskId: plan.branchRootTaskId)
        } else { editorPlan = plan }
        return PlanStepEditorSheet(
            mode: mode,
            plan: editorPlan,
            roles: roleOptions.isEmpty
                ? Array(Set(plan.nodes.map(\.roleKey))).sorted().map { PlanRoleOption(key: $0, title: graphTitle(for: $0)) }
                : roleOptions,
            pendingSlots: Set(plan.nodes.filter { isEditable($0, in: plan) }.map(\.slotKey)),
            roleTitle: graphTitle(for:),
            onSave: { op in await apply(op, to: plan) }
        )
    }

    private func planWith(_ id: String) -> ApiCollaborationPlan? {
        if plan?.id == id { return plan }
        if draftPlan?.id == id { return draftPlan }
        return nil
    }

    private func subtaskFor(plan: ApiCollaborationPlan, slot: String) -> ApiSubtask? {
        let node = plan.nodes.first { $0.slotKey == slot }
        let sourcePlan = node?.sourcePlanId ?? plan.id
        let sourceSlot = node?.sourceSlotKey ?? slot
        let source = node?.taskId.flatMap { detailSubtasks[$0] } ?? (subtasks + planSubtasks)
        return source.first { $0.collaborationPlanId == sourcePlan && $0.planNodeKey == sourceSlot }
    }

    /// Менять можно только неначатый шаг и только владельцу: у черновика —
    /// любой, у запущенного — без галочки и без состояния работы.
    private func isEditable(_ node: ApiCollaborationPlanNode, in plan: ApiCollaborationPlan) -> Bool {
        guard isOwner, allowsPlanChanges, !node.isSkipped else { return false }
        if plan.branchSnapshot != nil {
            return plan.status == "draft" && node.sourcePlanStatus == "draft"
        }
        if plan.status != "approved" { return true }
        guard let subtask = subtaskFor(plan: plan, slot: node.slotKey) else { return true }
        return !subtask.done && subtask.agentState == nil
    }

    private func canAddSteps(to plan: ApiCollaborationPlan) -> Bool {
        guard plan.branchSnapshot == nil, isOwner, allowsPlanChanges else { return false }
        // Утверждённый командный план дополняется на полотне «Координации»
        // (владелец 05.11.2026). Здесь плюс остаётся для черновика и для плана
        // из одного оркестратора: у них «Координации» нет.
        if plan.status == "approved", !CoordinationBoard.isOrchestratorOnly(plan) { return false }
        // Идущий план владелец тоже дополняет: когда круги доработки исчерпаны,
        // сервер оставляет решение за ним (07.10.2026).
        return true
    }

    /// Перенос шага родителя между подготовкой и итогом (владелец 12.10.2026).
    private func setPhase(_ node: ApiCollaborationPlanNode, _ phase: String, in plan: ApiCollaborationPlan) async {
        guard !isApplying else { return }
        isApplying = true
        defer { isApplying = false }
        do {
            _ = try await api.setCollaborationPlanNodePhase(
                taskId: taskId, planId: node.sourcePlanId ?? plan.id,
                slot: node.sourceSlotKey ?? node.slotKey, phase: phase)
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    @discardableResult
    private func apply(_ op: ApiPlanOp, to plan: ApiCollaborationPlan) async -> String? {
        guard !isApplying else { return "Операция уже выполняется" }
        isApplying = true
        defer { isApplying = false }
        do {
            let updated = try await api.applyCollaborationPlanOps(taskId: taskId, planId: plan.id,
                                                                  baseVersion: plan.version, ops: [op], branchSnapshot: plan.branchSnapshot)
            replace(updated)
            await reloadSubtasks()
            return nil
        } catch {
            errorMessage = error.localizedDescription
            await load()
            return error.localizedDescription
        }
    }

    /// Вернуть сданную работу роли с замечанием владельца (07.10.2026).
    /// Сданный шаг на сервере — история, его не переоткрывают: роль получает
    /// новый шаг «доработка» сразу после возвращаемого, а ещё не начатые шаги,
    /// которые ждали возвращаемый, ждут и доработку. В плане ветки правка
    /// уходит в план той карточки, которой принадлежит шаг.
    private func rework(_ node: ApiCollaborationPlanNode, remark: String, in plan: ApiCollaborationPlan) async {
        guard !isApplying, !remark.isEmpty else { return }
        isApplying = true
        defer { isApplying = false }
        let waiting = plan.edges.filter { $0.fromSlotKey == node.slotKey }
            .compactMap { edge in plan.nodes.first { $0.slotKey == edge.toSlotKey } }
            .filter { next in
                guard next.sourcePlanId == node.sourcePlanId, !next.isSkipped else { return false }
                guard let step = subtaskFor(plan: plan, slot: next.slotKey) else { return true }
                return !step.done && step.agentState == nil
            }
            .map { $0.sourceSlotKey ?? $0.slotKey }
        let op = ApiPlanOp(op: "add_step", roleKey: node.roleKey,
                           expectedResult: "Доработка по замечаниям владельца: \(remark)",
                           instructions: remark, after: [node.sourceSlotKey ?? node.slotKey],
                           before: waiting.isEmpty ? nil : waiting)
        let isLocal = node.sourcePlanId == nil || node.sourcePlanId == plan.id
        do {
            try await api.applyCollaborationPlanOps(taskId: node.taskId ?? taskId, planId: node.sourcePlanId ?? plan.id,
                                                    baseVersion: isLocal ? plan.version : nil, ops: [op], reason: remark)
        } catch {
            errorMessage = error.localizedDescription
        }
        await reloadSubtasks()
        await load()
    }

    /// Точечное действие по одному шагу: запустить, прервать, сбросить попытку.
    private func perform(_ control: PlanStepControl, on subtask: ApiSubtask) async {
        guard !isApplying else { return }
        isApplying = true
        defer { isApplying = false }
        do {
            switch control {
            case .run: try await api.runPlanStep(subtaskId: subtask.id)
            case .cancel: try await api.cancelPlanStep(subtaskId: subtask.id)
            case .reset: try await api.resetPlanStep(subtaskId: subtask.id)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        await reloadSubtasks()
        await load()
    }

    private func decide(_ proposal: ApiPlanProposal, approve: Bool, in plan: ApiCollaborationPlan) async {
        guard !isApplying else { return }
        isApplying = true
        defer { isApplying = false }
        do {
            let updated = try await api.decideCollaborationPlanProposal(taskId: taskId, planId: plan.id,
                                                                        proposalId: proposal.id, approve: approve)
            replace(updated)
            await reloadSubtasks()
        } catch {
            errorMessage = error.localizedDescription
            await load()
        }
    }

    private func replace(_ updated: ApiCollaborationPlan) {
        withAnimation(.snappy(duration: 0.25)) {
            state.replace(updated)
            if draftPlan?.id == updated.id { pendingBranchSnapshot = updated.branchSnapshot }
        }
    }

    private func reloadSubtasks() async {
        if let fresh = try? await api.subtasks(taskId: taskId) {
            let steps = fresh.filter { $0.collaborationPlanId != nil }
            if state.subtasks != steps { state.subtasks = steps }
        }
    }

    // MARK: - Предложения ролей и «Добавить шаг»

    @ViewBuilder
    private func ownerControls(for plan: ApiCollaborationPlan) -> some View {
        if isOwner {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                ForEach(plan.pendingProposals ?? []) { proposal in
                    proposalCard(proposal, plan: plan)
                }
                if canAddSteps(to: plan) {
                    Button {
                        sheet = .add(planID: plan.id)
                    } label: {
                        Label("Добавить шаг", systemImage: "plus.circle")
                            .tfText(.action)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.tfDim)
                    .disabled(isApplying)
                    .accessibilityIdentifier("plan-add-step")
                }
            }
            .padding(.top, TFSpacing.xs)
        }
    }

    private func proposalCard(_ proposal: ApiPlanProposal, plan: ApiCollaborationPlan) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("\(proposal.actorName ?? "Роль") предлагает изменить план")
                .tfText(.action)
                .fontWeight(.semibold)
                .foregroundStyle(Color.tfText)
            ForEach(Array(proposal.ops.enumerated()), id: \.offset) { _, op in
                Text(Self.describe(op, title: graphTitle(for:)))
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
            if let reason = proposal.reason, !reason.isEmpty {
                Text(reason)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
            HStack(spacing: TFSpacing.md) {
                Button("Одобрить") { Task { await decide(proposal, approve: true, in: plan) } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tfGreen)
                Button("Отклонить", role: .destructive) { Task { await decide(proposal, approve: false, in: plan) } }
                    .buttonStyle(.bordered)
            }
            .disabled(isApplying)
            .controlSize(.small)
        }
        .padding(TFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfOrange.opacity(0.08), in: RoundedRectangle(cornerRadius: TFRadius.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("plan-proposal")
    }

    static func describe(_ op: ApiPlanOp, title: (String) -> String) -> String {
        switch op.op {
        case "add_step": return "Новый шаг — \(title(op.roleKey ?? "")): \(op.expectedResult ?? "")"
        case "rework": return "Доработка — \(title(op.roleKey ?? "builder")): \(op.defects ?? "")"
        case "skip_step": return "Пропустить шаг: \(op.reason ?? "")"
        case "remove_step": return "Удалить шаг"
        default: return "Изменить шаг"
        }
    }

    /// Черновик целиком: та же раскладка графа, что у approved — владелец
    /// должен видеть роли и порядок ДО утверждения. Кнопка «Утвердить» —
    /// в меню «Ещё» карточки, не здесь.
    @ViewBuilder
    private func draftSection(_ draft: ApiCollaborationPlan) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            Text("Черновик плана — роли ещё не запущены")
                .tfText(.caption)
                .foregroundStyle(Color.tfOrange)
            content(for: draft)
        }
        .padding(.bottom, TFSpacing.sm)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func content(for plan: ApiCollaborationPlan) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(plan.branchSnapshot == nil ? Self.profileLabel(plan.profile) : "Общий план ветки")
                .tfText(.title)
                .fontWeight(.regular)
                .foregroundStyle(Color.tfText)
            if plan.branchTeam != nil, focusTaskID == nil {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    if let role = plan.branchResponsibleRole {
                        Text("Ответственный за итог: \(graphTitle(for: role))")
                            .tfText(.action)
                            .accessibilityIdentifier("branch.responsible")
                    }
                    Text("Дочерние вкладки в работе: \(plan.activeChildTaskIDs.count)")
                        .tfText(.caption).foregroundStyle(Color.tfSub)
                    Text("Сверху вниз — порядок работы; стоящие рядом идут параллельно")
                        .tfText(.caption).foregroundStyle(Color.tfSub)
                }
            }
            CollaborationPlanGraph(
                entries: graphEntries(for: plan),
                edges: graphEdges(for: plan),
                returns: graphReturns(for: plan),
                reworkReturns: graphReworkReturns(for: plan),
                attemptRows: false,
                limitExhausted: limitExhausted,
                onTap: { slot in
                    // В суженном плане дочерней ключ узла — это его слот; в
                    // круговом графе ветки — роль, и слот ищется по роли.
                    if focusTaskID != nil || plan.branchTeam != nil {
                        sheet = .detail(planID: plan.id, slot: slot)
                        return
                    }
                    // Детали того же конкретного шага, от которого взято состояние.
                    let latest = reworkCollapse(for: plan).latest[slot] ?? slot
                    sheet = .detail(planID: plan.id, slot: latest)
                }
            )
            ownerControls(for: plan)
        }
        .accessibilityElement(children: .contain)
    }

    /// Базовое состояние узла из его подзадачи — без «ready»: та считается
    /// отдельно в `CollaborationPlanGraph` из entries+edges (нужен полный
    /// список узлов, а не один).
    private func baseState(for subtask: ApiSubtask?, plan: ApiCollaborationPlan) -> String {
        Self.baseState(for: subtask, planStatus: plan.status)
    }

    static func baseState(for subtask: ApiSubtask?, planStatus: String) -> String {
        guard planStatus == "approved", let subtask else { return "waiting" }
        if subtask.done { return subtask.result?.hasPrefix("changes_requested:") == true ? "returned" : "accepted" }
        switch subtask.agentState {
        case .inProgress: return "active"
        case .blocked: return "blocked"
        case .review: return "review"
        case .todo, .none: return subtask.state == .running ? "active" : "waiting"
        }
    }

    /// Узлы карточки, до которой сужаем план ветки. Свой план карточки (не
    /// агрегат ветки) не сужается — он уже про неё. Агрегат корня сужаем по
    /// `task_id` узла: это и есть прямой срез готовой структуры.
    private func focusedNodes(in plan: ApiCollaborationPlan) -> [ApiCollaborationPlanNode] {
        guard let focus = focusTaskID, plan.branchTeam != nil else { return plan.nodes }
        return plan.nodes.filter { $0.taskId == focus }
    }

    /// Рисовать ли граф: в суженном режиме — только когда у карточки есть
    /// шаги в плане. Иначе секция не должна показывать пустой граф.
    private func showsGraph(_ plan: ApiCollaborationPlan) -> Bool {
        focusTaskID == nil || !focusedNodes(in: plan).isEmpty
    }

    private func graphEntries(for plan: ApiCollaborationPlan) -> [CollaborationPlanGraph.Entry] {
        // Дочерняя ветки: тот же общий план, суженный до её шагов.
        if focusTaskID != nil {
            return focusedNodes(in: plan).map { node in
                let subtask = subtaskFor(plan: plan, slot: node.slotKey)
                return .init(
                    slotKey: node.slotKey,
                    roleKey: node.roleKey,
                    title: graphTitle(for: node.roleKey),
                    taskTitle: node.taskTitle,
                    workTitle: subtask?.title ?? node.instructions.flatMap { $0.isEmpty ? nil : $0 } ?? node.expectedResult,
                    state: node.isSkipped ? "skipped" : node.executionState ?? baseState(for: subtask, plan: plan),
                    badge: node.responsible == true ? "ответственный" : Self.badge(for: node),
                    iteration: node.iteration ?? 0
                )
            }
        }
        // Родитель ветки (владелец 12.10.2026): не круг по ролям, а иерархия
        // по карточкам. Строка на карточку: сверху подготовка родителя, ниже
        // дочерние, внизу итог родителя; колонка — номер порядка шага.
        if plan.branchTeam != nil {
            let cards = Dictionary((plan.branchCards ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let finalLane = Int.max
            func laneKey(_ node: ApiCollaborationPlanNode) -> Int {
                guard let id = node.taskId, id != taskId, let card = cards[id] else {
                    return node.branchPhase == "before" ? 0 : finalLane
                }
                return max(1, card.tabNumber)
            }
            let keys = Set(plan.nodes.map(laneKey)).sorted()
            // Ступень дочерней: 1, если ничего не ждёт, иначе на одну ниже самой
            // поздней из тех, кого ждёт. Одинаковая ступень — идут параллельно.
            let waitsOf = Dictionary((plan.branchCards ?? []).map { (max(1, $0.tabNumber), $0.waitsForNumbers ?? []) },
                                     uniquingKeysWith: { first, _ in first })
            var levelMemo: [Int: Int] = [:]
            func level(_ number: Int, _ path: Set<Int>) -> Int {
                if let known = levelMemo[number] { return known }
                guard !path.contains(number) else { return 1 }
                let value = (waitsOf[number] ?? []).map { level($0, path.union([number])) + 1 }.max() ?? 1
                levelMemo[number] = value
                return value
            }
            let childKeys = keys.filter { $0 != 0 && $0 != finalLane }
            let lastLevel = childKeys.map { level($0, []) }.max() ?? 0
            func stage(_ key: Int) -> Int { key == 0 ? 0 : key == finalLane ? lastLevel + 1 : level(key, []) }
            func column(_ key: Int) -> Int {
                guard key != 0, key != finalLane else { return 0 }
                return childKeys.filter { level($0, []) == level(key, []) }.firstIndex(of: key) ?? 0
            }
            return plan.nodes.map { node in
                let key = laneKey(node)
                let subtask = subtaskFor(plan: plan, slot: node.slotKey)
                var title: String
                if key == 0 { title = "Родитель · подготовка" }
                else if key == finalLane { title = "Родитель · итог" }
                else {
                    title = "№\(key) \(node.taskTitle ?? "")"
                    let waits = node.taskId.flatMap { cards[$0]?.waitsForNumbers } ?? []
                    if !waits.isEmpty { title += " · ждёт " + waits.map { "№\($0)" }.joined(separator: ", ") }
                }
                return .init(
                    slotKey: node.slotKey,
                    roleKey: node.roleKey,
                    title: graphTitle(for: node.roleKey),
                    taskTitle: node.taskTitle,
                    workTitle: subtask?.title ?? node.instructions.flatMap { $0.isEmpty ? nil : $0 } ?? node.expectedResult,
                    state: node.isSkipped ? "skipped" : node.executionState ?? baseState(for: subtask, plan: plan),
                    badge: node.responsible == true ? "ответственный" : Self.badge(for: node),
                    iteration: node.iteration ?? 0,
                    lane: keys.firstIndex(of: key) ?? 0,
                    laneTitle: title,
                    order: node.order ?? 1,
                    stage: stage(key),
                    column: column(key)
                )
            }
        }
        // Одиночная задача: круги доработки сведены к исходным местам,
        // состояние места — у последней попытки (владелец 27.10.2026).
        let collapsed = reworkCollapse(for: plan)
        let byKey = Dictionary(plan.nodes.map { ($0.slotKey, $0) }, uniquingKeysWith: { first, _ in first })
        return collapsed.slots.compactMap { slot in
            guard let place = byKey[slot] else { return nil }
            let node = collapsed.latest[slot].flatMap { byKey[$0] } ?? place
            let subtask = subtaskFor(plan: plan, slot: node.slotKey)
            return .init(
                slotKey: place.slotKey,
                roleKey: place.roleKey,
                title: graphTitle(for: place.roleKey),
                taskTitle: place.taskTitle,
                workTitle: subtask?.title ?? node.instructions.flatMap { $0.isEmpty ? nil : $0 } ?? node.expectedResult,
                state: node.isSkipped ? "skipped" : node.executionState ?? baseState(for: subtask, plan: plan),
                badge: place.responsible == true ? "ответственный" : Self.badge(for: place)
            )
        }
    }

    private func reworkCollapse(for plan: ApiCollaborationPlan) -> PlanReworkCollapse.Result {
        PlanReworkCollapse.collapse(
            nodes: plan.nodes.map { .init(slotKey: $0.slotKey, iteration: $0.iteration ?? 0, reworkOfKey: $0.reworkOfKey, roleKey: $0.roleKey) },
            edges: plan.edges.map { .init(from: $0.fromSlotKey, to: $0.toSlotKey) },
            limitExhausted: limitExhausted
        )
    }

    /// Стрелки возврата снизу вверх — только у одиночной задачи, где круги
    /// доработки свёрнуты в исходные места.
    private func graphReworkReturns(for plan: ApiCollaborationPlan) -> [PlanReworkCollapse.Return] {
        guard focusTaskID == nil, plan.branchTeam == nil else { return [] }
        return reworkCollapse(for: plan).returns
    }

    /// Пометка шага, который не из исходного шаблона.
    private static func badge(for node: ApiCollaborationPlanNode) -> String? {
        switch node.origin {
        case "role": return node.roleKey == "critic_verifier" && (node.instructions?.hasPrefix("[taskflow:final-review]") ?? false) ? "присоединился" : "добавлен ролью"
        case "rework": return node.roleKey == "critic_verifier" ? "повторная проверка \(node.iteration ?? 1)" : "доработка \(node.iteration ?? 1)"
        default: return nil
        }
    }

    private func graphEdges(for plan: ApiCollaborationPlan) -> [ApiCollaborationPlanEdge] {
        // Срез дочерней сохраняет все зависимости, включая переходы к доработке.
        // Его раскладка совпадает с обычным графом одиночной задачи.
        if focusTaskID != nil {
            let slots = Set(focusedNodes(in: plan).map(\.slotKey))
            return plan.edges.filter {
                slots.contains($0.fromSlotKey) && slots.contains($0.toSlotKey)
            }
        }
        guard plan.branchTeam == nil else { return plan.edges }
        let condition = Dictionary(plan.edges.map { ("\($0.fromSlotKey)>\($0.toSlotKey)", $0.startCondition) },
                                   uniquingKeysWith: { first, _ in first })
        return reworkCollapse(for: plan).edges.map {
            ApiCollaborationPlanEdge(fromSlotKey: $0.from, toSlotKey: $0.to,
                                     startCondition: condition["\($0.from)>\($0.to)"] ?? "submitted")
        }
    }

    /// Возвраты между ролями в общем плане ветки: ключ «кто вернул:кому»,
    /// значение — отработаны ли все такие возвраты (шаг-доработка сдан).
    private func graphReturns(for plan: ApiCollaborationPlan) -> [String: Bool] {
        // Дочерняя: то же правило «вернул → доработка», только ключи — слоты
        // её шагов (в круговом графе роль узла и была его ключом).
        // Дочерняя: возвраты рисуются дугой внутри строки попытки
        // (см. `rowReturns` у графа), словарём их не считаем.
        if focusTaskID != nil { return [:] }
        return [:]
    }

    static func stateLabel(_ state: String) -> String {
        switch state {
        case "returned": "Вернул на доработку"
        case "waiting": "Ждёт"
        case "ready": "Готов к старту"
        case "active": "В работе"
        case "blocked": "Заблокирован"
        case "review": "На проверке"
        case "accepted": "Принято"
        case "skipped": "Пропущен"
        default: state
        }
    }

    private func graphTitle(for roleKey: String) -> String {
        switch roleKey {
        case "designer": "Дизайнер"
        case "critic_verifier": "Критик"
        default: title(for: roleKey)
        }
    }

    private func title(for roleKey: String) -> String {
        roleTitles[roleKey] ?? roleKey
    }

    private func load(force: Bool = true) async {
        await state.load(taskID: taskId, reloadToken: reloadToken, force: force, isOwner: isOwner, focusChildID: focusTaskID)
        if hasApprovedPlan != state.isVisible { hasApprovedPlan = state.isVisible }
        let approvalID = isOwner ? draftPlan?.id : nil
        if pendingApprovalPlanId != approvalID { pendingApprovalPlanId = approvalID }
        let snapshot = isOwner ? draftPlan?.branchSnapshot : nil
        if pendingBranchSnapshot != snapshot { pendingBranchSnapshot = snapshot }
    }

    private static func profileLabel(_ profile: String) -> String {
        switch profile {
        case "single_executor": "Один исполнитель"
        case "research": "Исследование"
        case "delivery": "Доставка"
        case "full_cycle": "Полный цикл"
        case "manual": "Вручную"
        case "product_feature": "Продуктовая фича"
        case "bug_regression": "Баг или регрессия"
        case "ux_concept": "UX-концепция"
        case "api_integration": "API-интеграция"
        case "audit": "Аудит"
        case "orchestrated": "Оркестратор"
        default: profile
        }
    }
}

/// Компактная схема зависимостей approved-плана. Подписываем только состояние
/// роли: источник ожидания считывается по входящим линиям, поэтому текст не
/// дублирует сам граф.
private struct CollaborationPlanGraph: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    struct Entry: Identifiable {
        let slotKey: String
        let roleKey: String
        let title: String
        var taskTitle: String? = nil
        var workTitle: String? = nil
        /// waiting | ready | active | blocked | review | accepted. `ready`
        /// сюда не приходит напрямую (см. `CollaborationPlanView.baseState`)
        /// — считается ниже, в `readyState(for:)`, из entries+edges.
        let state: String
        /// «добавлен ролью», «доработка 1» — шаг не из исходного шаблона.
        var badge: String?
        var taskNumbers: [Int] = []
        var tabStates: [Int: String] = [:]
        /// Номер попытки: 0 — старт, 1 — первая доработка, 2 — вторая.
        /// В цепочке попыток по нему узлы раскладываются друг за другом.
        var iteration: Int = 0
        var isParticipant = false
        /// Иерархия ветки: строка карточки, её подпись и номер порядка шага.
        var lane: Int? = nil
        var laneTitle: String? = nil
        var order: Int? = nil
        /// Ступень сверху вниз и место в ней: параллельные карточки стоят рядом.
        var stage: Int = 0
        var column: Int = 0

        var id: String { slotKey }
    }

    let entries: [Entry]
    let edges: [ApiCollaborationPlanEdge]
    /// Тап по шагу — подробности и правка (живой план, 01.10.2026).
    /// Круговой граф: возвраты между ролями, «кто вернул:кому» → отработан ли.
    var returns: [String: Bool] = [:]
    /// Возвраты на доработку в свёрнутом графе: снизу вверх, от того, кто
    /// вернул, к исполнителю. Цвет по кругу: 1 жёлтый, 2 оранжевый, 3 красный.
    var reworkReturns: [PlanReworkCollapse.Return] = []
    /// Цепочка попыток: каждая попытка — своя горизонтальная строка, строки
    /// друг под другом (0 → I → II) и между собой НЕ соединяются ничем.
    /// Какой заход был и с кого начался — видно по номеру над строкой и по
    /// тому, с какой роли строка открывается.
    var attemptRows = false
    /// Лимит доработок исчерпан — в конце последнего захода рисуется «!».
    var limitExhausted = false
    var onTap: (String) -> Void = { _ in }

    private var isRing: Bool { entries.contains(where: \.isParticipant) }
    /// Иерархия ветки (владелец 12.10.2026): время идёт только сверху вниз.
    /// Блок — карточка: подготовка родителя, дочерние, итог. Дочерние, которые
    /// могут идти параллельно, стоят рядом; те, что ждут друг друга, — друг
    /// под другом. Внутри блока шаги тоже сверху вниз, параллельные — рядом.
    private var isLanes: Bool { entries.contains { $0.lane != nil } }
    private var laneLabelHeight: CGFloat { 22 }
    private var laneStepGap: CGFloat { 16 }
    private var laneBlockGap: CGFloat { 6 }
    private var laneStageGap: CGFloat { 20 }
    private struct LaneBlock {
        let lane: Int
        let title: String
        let stage: Int
        let column: Int
        let orders: [Int]
        let maxParallel: Int
    }
    private var laneStages: [[LaneBlock]] {
        let blocks = Set(entries.compactMap(\.lane)).sorted().map { lane -> LaneBlock in
            let items = entries.filter { $0.lane == lane }
            let byOrder = Dictionary(grouping: items, by: { $0.order ?? 1 })
            return LaneBlock(lane: lane, title: items.first?.laneTitle ?? "", stage: items.first?.stage ?? 0,
                             column: items.first?.column ?? 0, orders: byOrder.keys.sorted(),
                             maxParallel: byOrder.values.map(\.count).max() ?? 1)
        }
        return Dictionary(grouping: blocks, by: \.stage).sorted { $0.key < $1.key }
            .map { $0.value.sorted { $0.column < $1.column } }
    }
    private func laneBlockWidth(_ block: LaneBlock) -> CGFloat {
        // Узкая колонка — ровно под шаг: шесть параллельных дочерних должны
        // помещаться на экране без прокрутки вбок.
        CGFloat(block.maxParallel) * nodeWidth + CGFloat(block.maxParallel - 1) * 12
    }
    private func laneBlockHeight(_ block: LaneBlock) -> CGFloat {
        laneLabelHeight + CGFloat(block.orders.count) * nodeHeight + CGFloat(max(0, block.orders.count - 1)) * laneStepGap
    }
    private var lanesWidth: CGFloat {
        24 + (laneStages.map { stage in
            stage.map(laneBlockWidth).reduce(0, +) + CGFloat(stage.count - 1) * laneBlockGap
        }.max() ?? 0)
    }
    private var lanesHeight: CGFloat {
        laneStages.map { $0.map(laneBlockHeight).max() ?? 0 }.reduce(0, +)
            + CGFloat(max(0, laneStages.count - 1)) * laneStageGap + 8
    }
    /// Рамка блока каждой карточки и ширина, доступная её подписи.
    private func laneFrames(width: CGFloat) -> [(block: LaneBlock, rect: CGRect, labelWidth: CGFloat)] {
        var result: [(block: LaneBlock, rect: CGRect, labelWidth: CGFloat)] = []
        var y: CGFloat = 0
        for stage in laneStages {
            let total = stage.map(laneBlockWidth).reduce(0, +) + CGFloat(stage.count - 1) * laneBlockGap
            var x = max(12, (width - total) / 2)
            for block in stage {
                let w = laneBlockWidth(block)
                result.append((block, CGRect(x: x, y: y, width: w, height: laneBlockHeight(block)),
                               stage.count == 1 ? width - 24 : w))
                x += w + laneBlockGap
            }
            y += (stage.map(laneBlockHeight).max() ?? 0) + laneStageGap
        }
        return result
    }
    @ScaledMetric(relativeTo: .body) private var nodeHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var nodeWidth: CGFloat = 260
    /// Изгиб пары «возврат — отработка»: малый, чтобы стрелки шли рядом.
    private let returnBend: CGFloat = 16
    private var rowStep: CGFloat { nodeHeight + 20 }

    /// Узлы, которые уже отработали («accepted»). Их домики красим зелёным, а
/// входящие в них связи гасим: путь пройден, ждать там больше нечего
/// (владелец 12.10.2026).
    private var finishedSlots: Set<String> {
        Set(entries.filter { $0.state == "accepted" }.map(\.slotKey))
    }

    /// waiting-узел, у которого предшественники (если есть) все уже done
    /// ("accepted") — сервер такой узел стартует сам почти мгновенно,
    /// «ready» здесь наблюдается только в окне до автостарта или если
    /// автостарт сорвался (тогда есть ручной POST /api/subtasks/:id/run —
    /// см. planSubtaskAdmission.ts). Артефактные edges с явным
    /// start_condition="accepted" клиент отличить от «сдано, но не
    /// принято» не может (нет статуса версии артефакта) — упрощение,
    /// сознательно принятое ради того, чтобы не тащить сюда ещё один
    /// запрос ради редкого случая.
    private func readyStates() -> Set<String> {
        if entries.contains(where: { $0.taskTitle != nil }) {
            return Set(entries.filter { $0.state == "ready" }.map(\.slotKey))
        }
        let byKey = Dictionary(uniqueKeysWithValues: entries.map { ($0.slotKey, $0) })
        var ready: Set<String> = []
        for entry in entries where entry.state == "waiting" {
            let incoming = edges.filter { $0.toSlotKey == entry.slotKey }
            let satisfied = incoming.isEmpty || incoming.allSatisfy { ["accepted", "returned"].contains(byKey[$0.fromSlotKey]?.state ?? "") }
            if satisfied { ready.insert(entry.slotKey) }
        }
        return ready
    }

    private func displayState(_ entry: Entry, ready: Set<String>) -> String {
        ready.contains(entry.slotKey) ? "ready" : entry.state
    }

    var body: some View {
        let ready = readyStates()
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            HStack(spacing: TFSpacing.xs) {
                Text("\(ready.count) готов к старту")
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                Text("•")
                    .tfText(.action)
                    .foregroundStyle(Color.tfDim)
                Text("\(entries.filter { $0.state == "active" }.count) в работе")
                    .tfText(.action)
                    .foregroundStyle(Color.tfGreen)
            }

            GeometryReader { proxy in
                let maxColumns: CGFloat = isLinear
                    ? CGFloat(entries.count)
                    : CGFloat(Dictionary(grouping: entries, by: { levels[$0.slotKey] ?? 0 }).values.map(\.count).max() ?? 1)
                let columnGap: CGFloat = isLinear ? linearGap : TFSpacing.sm
                // Строки попыток шире канвы, если в попытке много шагов —
                // считаем ширину по самой длинной строке, иначе она уезжает
                // за край и её номер обрезается.
                let gridWidth: CGFloat = maxColumns * nodeWidth + max(0, maxColumns - 1) * columnGap
                let canvasWidth: CGFloat = max(proxy.size.width, isLanes ? lanesWidth : attemptRows ? widestAttemptRow : gridWidth)
                let places = layout(width: canvasWidth)
                let centers = places.mapValues { $0.center }

                ScrollView(.horizontal) {
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        for edge in edges {
                            guard let fromCenter = centers[edge.fromSlotKey], let toCenter = centers[edge.toSlotKey] else { continue }
                            // Возврат на доработку — оранжевым пунктиром. Проверяем
                            // ДО выбора вида графа: правило одно и для круга ветки,
                            // и для цепочки дочерней (ключи — роли в круге, слоты
                            // в цепочке), поэтому вид решает только форму стрелки.
                            if returns["\(edge.fromSlotKey):\(edge.toSlotKey)"] != nil {
                                let dashed = entries.contains(where: \.isParticipant)
                                    ? participantConnection(from: fromCenter, to: toCenter, maxBend: returnBend)
                                    : chainReturnLink(from: fromCenter, to: toCenter, width: canvasWidth)
                                context.stroke(dashed.line, with: .color(Color.tfOrange), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                context.stroke(dashed.head, with: .color(Color.tfOrange), lineWidth: 1.5)
                                continue
                            }
                            // Обычную обратную связь заменяет пунктир отработанного возврата (ниже).
                            if returns["\(edge.toSlotKey):\(edge.fromSlotKey)"] == true { continue }
                            if entries.contains(where: \.isParticipant) {
                                // Чужие домики на пути — связь должна обходить их
                                // (владелец 12.10.2026), а не резать поперёк.
                                let others = centers.filter { $0.key != edge.fromSlotKey && $0.key != edge.toSlotKey }.values
                                let link = participantConnection(from: fromCenter, to: toCenter, avoiding: Array(others))
                                // Связь В уже отработавший шаг (владелец 12.10.2026):
                                // такие стрелки только засоряли граф и читались
                                // как «ещё надо ждать». Зелёным — видно, что
                                // путь пройден.
                                //
                                // Тот же день, уточнение владельца: зелёный тут
                                // был приглушён до 0.42 и на тёмном фоне почти
                                // не читался («его даже не видно») — это бледнее
                                // соседнего зелёного «готов к старту» (0.8).
                                // Поднято до 0.85 и толщина линии до 1.8, чтобы
                                // отработавший путь был виден так же отчётливо.
                                let color = finishedSlots.contains(edge.toSlotKey)
                                    ? Color.tfGreen.opacity(0.85)
                                    : (ready.contains(edge.fromSlotKey) ? Color.tfGreen.opacity(0.8) : Color.tfDim.opacity(0.75))
                                let width = finishedSlots.contains(edge.toSlotKey) ? 1.8 : 1.2
                                context.stroke(link.line, with: .color(color), lineWidth: width)
                                context.stroke(link.head, with: .color(color), lineWidth: width)
                                continue
                            }
                            let horizontal = isLinear || ((attemptRows || isLanes) && abs(fromCenter.y - toCenter.y) < 1)
                            if isLinear, let a = levels[edge.fromSlotKey], let b = levels[edge.toSlotKey], b - a > 1 {
                                // Связь через несколько шагов идёт дугой НАД цепочкой, а не сквозь аватарки.
                                let lift = 8 + CGFloat(b - a - 1) * 6
                                let start = CGPoint(x: fromCenter.x, y: fromCenter.y - nodeHeight / 2)
                                let end = CGPoint(x: toCenter.x, y: toCenter.y - nodeHeight / 2)
                                var arc = Path()
                                arc.move(to: start)
                                arc.addLine(to: CGPoint(x: start.x, y: start.y - lift))
                                arc.addLine(to: CGPoint(x: end.x, y: start.y - lift))
                                arc.addLine(to: end)
                                arc.move(to: CGPoint(x: end.x - 4, y: end.y - 5))
                                arc.addLine(to: end)
                                arc.addLine(to: CGPoint(x: end.x + 4, y: end.y - 5))
                                let isReady = ready.contains(edge.fromSlotKey)
                                context.stroke(arc, with: .color(isReady ? Color.tfGreen.opacity(0.8) : Color.tfDim.opacity(0.65)), lineWidth: isReady ? 1.5 : 1)
                                continue
                            }
                            let upward = toCenter.y < fromCenter.y
                            let direction: CGFloat = toCenter.x > fromCenter.x ? 1 : -1
                            let from = horizontal
                                ? CGPoint(x: fromCenter.x + direction * nodeWidth / 2, y: fromCenter.y)
                                : CGPoint(x: fromCenter.x, y: fromCenter.y + (upward ? -nodeHeight / 2 : nodeHeight / 2))
                            let to = horizontal
                                ? CGPoint(x: toCenter.x - direction * nodeWidth / 2, y: toCenter.y)
                                : CGPoint(x: toCenter.x, y: toCenter.y + (upward ? nodeHeight / 2 : -nodeHeight / 2))
                            var path = Path()
                            path.move(to: from)
                            if horizontal {
                                path.addLine(to: to)
                            } else if to.y < from.y {
                                // Return links run beside the avatars, not through their faces.
                                let sideX = max(8, min(from.x, to.x) - nodeWidth)
                                path.addLine(to: CGPoint(x: sideX, y: from.y - 8))
                                path.addLine(to: CGPoint(x: sideX, y: to.y + 8))
                                path.addLine(to: CGPoint(x: to.x, y: to.y + 8))
                                path.addLine(to: to)
                            } else {
                                let middleY = (from.y + to.y) / 2
                                path.addLine(to: CGPoint(x: from.x, y: middleY))
                                path.addLine(to: CGPoint(x: to.x, y: middleY))
                                path.addLine(to: to)
                            }
                            if horizontal {
                                path.move(to: CGPoint(x: to.x - direction * 5, y: to.y - 4))
                                path.addLine(to: to)
                                path.addLine(to: CGPoint(x: to.x - direction * 5, y: to.y + 4))
                            } else {
                                path.move(to: CGPoint(x: to.x - 4, y: to.y + (upward ? 5 : -5)))
                                path.addLine(to: to)
                                path.addLine(to: CGPoint(x: to.x + 4, y: to.y + (upward ? 5 : -5)))
                            }
                            let isReadyPath = ready.contains(edge.fromSlotKey)
                            context.stroke(
                                path,
                                with: .color(isReadyPath ? Color.tfGreen.opacity(0.8) : Color.tfDim.opacity(0.65)),
                                lineWidth: isReadyPath ? 1.5 : 1
                            )
                        }
                        // Отработанный возврат — зелёным пунктиром обратно. Идём по
                        // связям, а не по ключам словаря: в цепочке дочерней ключ —
                        // это слот («карточка:шаг»), и сам содержит двоеточие, так
                        // что ключ не разделить. Направление обратное возврату.
                        for edge in edges where returns["\(edge.fromSlotKey):\(edge.toSlotKey)"] == true {
                            guard let fromCenter = centers[edge.toSlotKey], let toCenter = centers[edge.fromSlotKey] else { continue }
                            let link = entries.contains(where: \.isParticipant)
                                ? participantConnection(from: fromCenter, to: toCenter, maxBend: returnBend)
                                : chainReturnLink(from: fromCenter, to: toCenter, width: canvasWidth)
                            context.stroke(link.line, with: .color(Color.tfGreen), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            context.stroke(link.head, with: .color(Color.tfGreen), lineWidth: 1.5)
                        }
                        for item in reworkReturns {
                            guard let fromCenter = centers[item.from], let toCenter = centers[item.to] else { continue }
                            let link = chainReturnLink(from: fromCenter, to: toCenter, width: canvasWidth)
                            let color = Self.reworkColor(item.round)
                            context.stroke(link.line, with: .color(color), style: StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
                            context.stroke(link.head, with: .color(color), lineWidth: 1.8)
                        }
                    }

                    ForEach(laneFrames(width: canvasWidth), id: \.block.lane) { frame in
                        // В узкой колонке остаётся только номер карточки («№3»).
                        Text(frame.labelWidth < 90 ? String(frame.block.title.prefix { $0 != " " }) : frame.block.title)
                            .tfText(.caption).foregroundStyle(Color.tfSub).lineLimit(1)
                            .frame(width: frame.labelWidth, alignment: .center)
                            .position(x: frame.labelWidth > frame.rect.width ? canvasWidth / 2 : frame.rect.midX,
                                      y: frame.rect.minY + laneLabelHeight / 2 - 2)
                            .accessibilityIdentifier("plan-lane-\(frame.block.lane)")
                    }
                    ForEach(entries) { entry in
                        if let place = places[entry.slotKey] {
                            Button { onTap(entry.slotKey) } label: {
                                node(entry, state: displayState(entry, ready: ready))
                            }
                            .buttonStyle(.plain)
                            .frame(width: place.width, height: nodeHeight)
                            .position(place.center)
                            .accessibilityIdentifier("plan-node-\(entry.slotKey)")
                        }
                    }
                    // Номер попытки над её первым шагом: сразу видно, сколько
                    // заходов было и где начался следующий.
                    ForEach(attemptStarts) { entry in
                        if let place = places[entry.slotKey] {
                            Text(Self.attemptLabel(entry.iteration))
                                .tfText(.caption).fontWeight(.semibold)
                                .foregroundStyle(Color.tfDim)
                                .position(x: place.center.x, y: max(8, place.center.y - nodeHeight / 2 - 10))
                                .accessibilityIdentifier("plan-attempt-\(entry.iteration)")
                        }
                    }
                    // Попытки кончились — «!» в конце последнего захода.
                    if let last = lastAttemptNode, let place = places[last.slotKey] {
                        Text("!")
                            // Символ-предупреждение: кегль из шкалы (`.title` 17),
                            // жирность поверх ступени (LOCK-TYPOGRAPHY-UNIFY).
                            .tfText(.title)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.tfRed)
                            .position(x: place.center.x + nodeWidth, y: place.center.y)
                            .accessibilityIdentifier("plan-attempt-limit")
                    }
                }
                .frame(width: canvasWidth, height: graphHeight)
                }
            }
            .frame(height: graphHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Граф зависимостей рабочего процесса")
        }
    }

    @ViewBuilder
    private func node(_ entry: Entry, state: String) -> some View {
        ZStack(alignment: .topTrailing) {
            // Роль рисуется тем же `RoleAvatarView`, что и в «Команде», — с
            // портретом и его анимацией. Раньше здесь был голый `TFAvatar`
            // (цветной круг), и роли в графе стояли мёртвые (владелец
            // 12.10.2026). Анимацию ролика сдерживает общий бюджет видео в
            // `TFRolePortrait`: в графе одновременно крутится лишь несколько
            // кружков, остальные показывают статику.
            HStack(spacing: TFSpacing.sm) {
                RoleAvatarView(
                    initials: initials(for: entry.title),
                    tint: state == "active" ? Color.tfGreen.opacity(0.28) : Color.tfCard2,
                    size: nodeHeight,
                    role: entry.roleKey
                )
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text(entry.workTitle ?? entry.title)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(2)
                    Text(entry.title)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TFSpacing.lg)
            }
            .frame(width: nodeWidth, height: nodeHeight)
            .background(Color.tfCard, in: Capsule())
            Group {
                switch state {
                case "waiting":
                    Text("zz").tfText(.caption).fontWeight(.semibold)
                case "active":
                    Image(systemName: "hammer.fill").symbolEffect(.wiggle, options: .repeating, isActive: !reduceMotion)
                case "accepted":
                    Image(systemName: "checkmark")
                case "blocked", "returned":
                    Image(systemName: "exclamationmark")
                case "review":
                    Image(systemName: "eye")
                case "skipped":
                    Image(systemName: "minus")
                case "ready":
                    Circle().fill(Color.tfSub).frame(width: 6, height: 6)
                default:
                    EmptyView()
                }
            }
            .foregroundStyle(stateColor(state))
            .tfText(.caption)
            .padding(3)
        }
        .frame(width: nodeWidth, height: nodeHeight)
        .overlay(alignment: .bottom) {
            if !entry.taskNumbers.isEmpty {
                HStack(spacing: 4) {
                    ForEach(entry.taskNumbers, id: \.self) { number in
                        Group {
                            if number == 0 { Image(systemName: "house") }
                            else { Text(String(number)) }
                        }
                        .foregroundStyle(tabMarkerColor(entry.tabStates[number] ?? state))
                    }
                }
                    .tfText(.caption)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: 17)
            }
        }
        .overlay(alignment: .topLeading) {
            if isLanes, let order = entry.order {
                Text(String(order))
                    .tfText(.caption).fontWeight(.semibold)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, 3)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.workTitle ?? entry.title), \(entry.title), \(stateLabel(state)), \(entry.taskNumbers.map { number in "\(number == 0 ? "родительская вкладка" : "дочерняя вкладка \(number)"), \(stateLabel(entry.tabStates[number] ?? state))" }.joined(separator: "; "))")
        .accessibilityHint("Открыть задание и действия")
    }

    /// Уровень шага — самый длинный путь от корня: шаги одного уровня идут
    /// параллельно и стоят в одном ряду. Раскладка годится для любого плана,
    /// в том числе достроенного по ходу (раньше — только для full_cycle,
    /// остальное вытягивалось в колонку).
    private var levels: [String: Int] {
        if entries.contains(where: \.isParticipant) {
            return Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($0.element.slotKey, $0.offset / 3) })
        }
        // Строки попыток: «уровень» тут — позиция внутри своей попытки
        // (порядок работы по связям ЭТОЙ ЖЕ попытки; связь возврата ведёт в
        // следующую строку и порядок внутри неё не задаёт).
        if attemptRows {
            let iterationOf = Dictionary(uniqueKeysWithValues: entries.map { ($0.slotKey, $0.iteration) })
            let sameRound = edges.filter { iterationOf[$0.fromSlotKey] == iterationOf[$0.toSlotKey] }
            let incoming = Dictionary(grouping: sameRound, by: \.toSlotKey)
            var memo: [String: Int] = [:]
            func local(_ slot: String, _ path: Set<String>) -> Int {
                if let known = memo[slot] { return known }
                guard !path.contains(slot) else { return 0 }
                let preds = incoming[slot]?.map(\.fromSlotKey) ?? []
                let value = preds.map { local($0, path.union([slot])) + 1 }.max() ?? 0
                memo[slot] = value
                return value
            }
            return Dictionary(uniqueKeysWithValues: entries.map { ($0.slotKey, local($0.slotKey, [])) })
        }
        var memo: [String: Int] = [:]
        let incoming = Dictionary(grouping: edges, by: \.toSlotKey)
        func level(_ slot: String, _ path: Set<String>) -> Int {
            if let known = memo[slot] { return known }
            guard !path.contains(slot) else { return 0 }
            let preds = incoming[slot]?.map(\.fromSlotKey) ?? []
            let value = preds.map { level($0, path.union([slot])) + 1 }.max() ?? 0
            memo[slot] = value
            return value
        }
        return Dictionary(uniqueKeysWithValues: entries.map { ($0.slotKey, level($0.slotKey, [])) })
    }

    /// Зазор между соседними шагами в горизонтальной цепочке — место под стрелку.
    private let linearGap: CGFloat = 28

    /// Строки попыток: зазор между блоками, запас сверху под номер захода и
    /// зазор между параллельными ветками внутри блока.
    private let attemptRowGap: CGFloat = 30
    private let attemptTopPad: CGFloat = 22
    private let branchGap: CGFloat = 14

    /// Блоки заходов: внутри блока узлы стоят по позициям, и если цепочка
    /// раздваивается, обе ветки идут рядом — как в самом плане.
    private var attemptBlocks: [(iteration: Int, height: CGFloat, columns: Int)] {
        let levelOf = levels
        return Set(entries.map(\.iteration)).sorted().map { iteration in
            let grouped = Dictionary(grouping: entries.filter { $0.iteration == iteration },
                                     by: { levelOf[$0.slotKey] ?? 0 })
            let height = grouped.values
                .map { CGFloat($0.count) * nodeHeight + CGFloat(max(0, $0.count - 1)) * branchGap }
                .max() ?? nodeHeight
            return (iteration, height, (grouped.keys.max() ?? 0) + 1)
        }
    }

    /// Ширина самого широкого блока — по ней считается канва, иначе длинный
    /// заход уезжает за край и его номер обрезается.
    private var widestAttemptRow: CGFloat {
        var widest: CGFloat = 0
        for block in attemptBlocks {
            let width = CGFloat(block.columns) * nodeWidth + CGFloat(max(0, block.columns - 1)) * linearGap
            widest = max(widest, width)
        }
        // Место справа под знак «!» — попытки исчерпаны.
        return limitExhausted ? widest + 30 : widest
    }

    /// Последний по порядку работы узел последнего захода — рядом с ним «!».
    private var lastAttemptNode: Entry? {
        guard attemptRows, limitExhausted, let last = entries.map(\.iteration).max() else { return nil }
        let levelOf = levels
        return entries.filter { $0.iteration == last }
            .max { (levelOf[$0.slotKey] ?? 0) < (levelOf[$1.slotKey] ?? 0) }
    }

    /// Запас сверху под дуги связей, перескакивающих через шаги; без таких связей — ноль.
    private var linearTopPad: CGFloat {
        let levelOf = levels
        let spans = edges.map { (levelOf[$0.toSlotKey] ?? 0) - (levelOf[$0.fromSlotKey] ?? 0) }.filter { $0 > 1 }
        guard let widest = spans.max() else { return 0 }
        return 8 + CGFloat(widest - 1) * 6 + 6
    }

    /// Первый (по порядку работы) узел каждой попытки — рядом с ним ставится
    /// номер захода. Нулевая подписывается только если доработки были вообще.
    private var attemptStarts: [Entry] {
        guard attemptRows else { return [] }
        let levelOf = levels
        let hasReworks = entries.contains { $0.iteration > 0 }
        let groups = Dictionary(grouping: entries.filter { $0.iteration > 0 || hasReworks }, by: \.iteration)
        return groups.keys.sorted().compactMap { key in
            groups[key]?.min { (levelOf[$0.slotKey] ?? 0) < (levelOf[$1.slotKey] ?? 0) }
        }
    }

    /// Третий отказ — край: ход у владельца.
    private static func reworkColor(_ round: Int) -> Color {
        switch round {
        case ...1: Color.tfYellow
        case 2: Color.tfOrange
        default: Color.tfRed
        }
    }

    private static func attemptLabel(_ iteration: Int) -> String {
        switch iteration {
        case 0: "0"
        case 1: "I"
        case 2: "II"
        case 3: "III"
        default: "\(iteration)"
        }
    }

    /// Цепочка без ветвлений: на каждом уровне один шаг и все связи идут вперёд.
    private var isLinear: Bool {
        guard entries.count > 1, !isLanes, !entries.contains(where: \.isParticipant) else { return false }
        // Строки попыток раскладываются своим способом — по строке на попытку.
        if attemptRows { return false }
        let levelOf = levels
        let perLevel = Dictionary(grouping: entries, by: { levelOf[$0.slotKey] ?? 0 }).values
        guard perLevel.allSatisfy({ $0.count == 1 }) else { return false }
        return edges.allSatisfy { (levelOf[$0.toSlotKey] ?? 0) > (levelOf[$0.fromSlotKey] ?? 0) }
    }

    private var graphHeight: CGFloat {
        if isLanes { return lanesHeight }
        if entries.contains(where: \.isParticipant) { return 300 }
        // Строки попыток: блок на заход, внутри блока возможны параллельные ветки.
        if attemptRows {
            let blocks = attemptBlocks
            let rows = blocks.reduce(CGFloat(0)) { $0 + $1.height }
                + CGFloat(max(0, blocks.count - 1)) * attemptRowGap
            return attemptTopPad + rows + 8
        }
        if isLinear { return nodeHeight + linearTopPad }
        let rows = (levels.values.max() ?? 0) + 1
        return nodeHeight + CGFloat(rows - 1) * rowStep
    }

    private func layout(width: CGFloat) -> [String: (center: CGPoint, width: CGFloat)] {
        if isLanes {
            var result: [String: (center: CGPoint, width: CGFloat)] = [:]
            for frame in laneFrames(width: width) {
                let items = entries.filter { $0.lane == frame.block.lane }
                for (row, order) in frame.block.orders.enumerated() {
                    let group = items.filter { ($0.order ?? 1) == order }
                    let rowWidth = CGFloat(group.count) * nodeWidth + CGFloat(group.count - 1) * 12
                    for (index, item) in group.enumerated() {
                        result[item.slotKey] = (CGPoint(
                            x: frame.rect.midX - rowWidth / 2 + nodeWidth / 2 + CGFloat(index) * (nodeWidth + 12),
                            y: frame.rect.minY + laneLabelHeight + nodeHeight / 2 + CGFloat(row) * (nodeHeight + laneStepGap)
                        ), nodeWidth)
                    }
                }
            }
            return result
        }
        if entries.contains(where: \.isParticipant) {
            let radius = min(104, max(60, width / 2 - nodeWidth / 2 - 8))
            return Dictionary(uniqueKeysWithValues: entries.enumerated().map { index, entry in
                let angle = -CGFloat.pi / 2 + CGFloat(index) * 2 * .pi / CGFloat(max(entries.count, 1))
                return (entry.slotKey, (center: CGPoint(x: width / 2 + radius * cos(angle), y: 140 + radius * sin(angle)), width: nodeWidth))
            })
        }
        // Блоки заходов: внутри блока — сетка по позициям, поэтому развилка
        // (две роли на одной позиции) встаёт двумя линиями рядом.
        if attemptRows {
            let levelOf = levels
            var result: [String: (center: CGPoint, width: CGFloat)] = [:]
            var y = attemptTopPad
            for block in attemptBlocks {
                let grouped = Dictionary(grouping: entries.filter { $0.iteration == block.iteration },
                                         by: { levelOf[$0.slotKey] ?? 0 })
                let blockWidth = CGFloat(block.columns) * nodeWidth
                    + CGFloat(max(0, block.columns - 1)) * linearGap
                let startX = (width - blockWidth) / 2 + nodeWidth / 2
                for level in grouped.keys.sorted() {
                    for (index, item) in (grouped[level] ?? []).enumerated() {
                        result[item.slotKey] = (CGPoint(
                            x: startX + CGFloat(level) * (nodeWidth + linearGap),
                            y: y + nodeHeight / 2 + CGFloat(index) * (nodeHeight + branchGap)
                        ), nodeWidth)
                    }
                }
                y += block.height + attemptRowGap
            }
            return result
        }
        let levelOf = levels
        if isLinear {
            // Линейная цепочка — в одну строку слева направо: меньше места и пустоты (владелец 07.10.2026).
            let count = CGFloat(entries.count)
            let total = nodeWidth * count + linearGap * (count - 1)
            let startX = (width - total) / 2 + nodeWidth / 2
            let ordered = entries.sorted { (levelOf[$0.slotKey] ?? 0) < (levelOf[$1.slotKey] ?? 0) }
            return Dictionary(uniqueKeysWithValues: ordered.enumerated().map { index, entry in
                (entry.slotKey, (center: CGPoint(x: startX + CGFloat(index) * (nodeWidth + linearGap), y: linearTopPad + nodeHeight / 2), width: nodeWidth))
            })
        }
        let rows = Dictionary(grouping: entries, by: { levelOf[$0.slotKey] ?? 0 })
        var result: [String: (center: CGPoint, width: CGFloat)] = [:]
        for (row, items) in rows {
            let count = CGFloat(items.count)
            let gap = TFSpacing.sm
            let nodeWidth = self.nodeWidth
            let total = nodeWidth * count + gap * (count - 1)
            var x = (width - total) / 2 + nodeWidth / 2
            let y = nodeHeight / 2 + CGFloat(row) * rowStep
            for item in items {
                result[item.slotKey] = (CGPoint(x: x, y: y), nodeWidth)
                x += nodeWidth + gap
            }
        }
        return result
    }

    /// Directed curves use opposite sides for reciprocal edges. Their end
    /// points follow the tangents, so arrowheads remain outside the avatars.
    private func participantConnection(from source: CGPoint, to target: CGPoint, avoiding obstacles: [CGPoint] = [], maxBend: CGFloat = 44) -> (line: Path, head: Path) {
        let dx = target.x - source.x, dy = target.y - source.y
        let distance = max(1, hypot(dx, dy))
        let mid = CGPoint(x: (source.x + target.x) / 2, y: (source.y + target.y) / 2)
        func port(_ center: CGPoint, toward point: CGPoint) -> CGPoint {
            let length = max(1, hypot(point.x - center.x, point.y - center.y))
            return CGPoint(x: center.x + (point.x - center.x) / length * (nodeWidth / 2 + 12),
                           y: center.y + (point.y - center.y) / length * (nodeWidth / 2 + 12))
        }
        func curve(bend: CGFloat) -> (start: CGPoint, control: CGPoint, end: CGPoint) {
            let control = CGPoint(x: mid.x - dy / distance * bend, y: mid.y + dx / distance * bend)
            return (port(source, toward: control), control, port(target, toward: control))
        }
        func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x,
                           y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
        // Владелец 12.10.2026: связь «Архитектор → Разработчик» шла ПРЯМО через
        // домик дизайнера. Если дуга натыкается на чужой узел — увеличиваем
        // отклонение, пока не пройдёт мимо; предел — половина расстояния между
        // узлами, иначе дуга уехала бы за пределы круга.
        let clearance = nodeWidth / 2 + 8
        func passesThroughNode(_ c: (start: CGPoint, control: CGPoint, end: CGPoint)) -> Bool {
            for o in obstacles {
                if hypot(o.x - source.x, o.y - source.y) < 1 || hypot(o.x - target.x, o.y - target.y) < 1 { continue }
                for i in 1...24 {
                    if hypot((quad(c.start, c.control, c.end, CGFloat(i) / 25).x - o.x),
                             (quad(c.start, c.control, c.end, CGFloat(i) / 25).y - o.y)) < clearance { return true }
                }
            }
            return false
        }
        var chosen = curve(bend: min(maxBend, distance * 0.28))
        if passesThroughNode(chosen) {
            for factor in [1.4, 1.9, 2.6] as [CGFloat] {
                chosen = curve(bend: min(maxBend * factor, distance * 0.5))
                if !passesThroughNode(chosen) { break }
            }
        }
        let control = chosen.control
        let start = chosen.start
        let end = chosen.end
        let tangentLength = max(1, hypot(end.x - control.x, end.y - control.y))
        let ux = (end.x - control.x) / tangentLength, uy = (end.y - control.y) / tangentLength
        var line = Path()
        line.move(to: start)
        line.addQuadCurve(to: end, control: control)
        var head = Path()
        head.move(to: CGPoint(x: end.x - ux * 6 - uy * 3, y: end.y - uy * 6 + ux * 3))
        head.addLine(to: end)
        head.addLine(to: CGPoint(x: end.x - ux * 6 + uy * 3, y: end.y - uy * 6 - ux * 3))
        return (line, head)
    }

    /// Возврат соединяет боковые порты кругов; геометрия учитывает ширину канвы.
    /// Цвет круга и пунктир задаёт вызывающий Canvas.
    private func chainReturnLink(from source: CGPoint, to target: CGPoint, width: CGFloat) -> (line: Path, head: Path) {
        let route = PlanReturnGeometry.route(from: source, to: target, radius: nodeWidth / 2, width: width)
        var line = Path()
        line.move(to: route.start)
        line.addCurve(to: route.end, control1: route.control1, control2: route.control2)
        var head = Path()
        head.move(to: route.headLeft)
        head.addLine(to: route.end)
        head.addLine(to: route.headRight)
        return (line, head)
    }

    private func initials(for title: String) -> String {
        let words = title.split(separator: " ")
        return words.prefix(2).compactMap(\.first).map(String.init).joined()
    }

    private func stateLabel(_ state: String) -> String {
        CollaborationPlanView.stateLabel(state)
    }

    private func tabMarkerColor(_ state: String) -> Color {
        switch state {
        case "accepted": .tfSub
        case "active": .tfGreen
        case "blocked", "returned": .tfOrange
        case "review": .tfBlue
        case "skipped": .tfDim
        default: .tfSub
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        // Единая палитра статусов (владелец 12.10.2026): в работе — зелёный,
        // ждёт приёмки — синий, заблокировано — оранжевый, в очереди и
        // выполнено — серый.
        case "ready": .tfSub
        case "active": .tfGreen
        case "blocked", "returned": .tfOrange
        case "review": .tfBlue
        case "accepted": .tfSub
        case "skipped": .tfDim
        default: .tfSub
        }
    }

    /// Цвет домика и номеров дочерних под аватаром (`⌂` + порядковые номера).
    ///
    /// 12.10.2026, поручение владельца: эти подписи — главный носитель
    /// информации о том, что заблокировано и где («по цифре сразу видно,
    /// какая по порядковому номеру дочерняя задача заблокирована»), поэтому
    /// они повторяют цвет состояния узла, а не всегда серые. Раньше подпись
    /// была всегда `tfSub`, и отработавший узел внизу выглядел так же, как
    /// пустой. Галочки на аватарках владелец трогать не просил.
    private func taskNumbersColor(_ state: String) -> Color {
        switch state {
        case "accepted": .tfSub
        case "active": .tfGreen
        case "blocked", "returned": .tfOrange
        case "review": .tfBlue
        case "skipped": .tfDim
        default: .tfSub
        }
    }
}
