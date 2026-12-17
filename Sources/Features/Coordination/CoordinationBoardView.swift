import SwiftUI
import Observation

/// Этап полотна глазами владельца: узел плана плюс его подзадача.
struct CoordinationStage: Identifiable {
    let node: ApiCollaborationPlanNode
    let subtask: ApiSubtask?
    let stateKey: String
    /// Этап ещё не начат: его можно менять, а другие могут его ждать.
    let isPending: Bool

    var id: String { node.slotKey }
    var label: String { WorkflowStepText.stateLabel(stateKey) }
    var isDone: Bool { subtask?.done == true || stateKey == "accepted" }
    var isSkipped: Bool { node.isSkipped }
    var needsOwner: Bool { stateKey == "blocked" || stateKey == "returned" }
    var isActive: Bool { stateKey == "active" || stateKey == "review" }

    var result: String? {
        guard !isSkipped, let text = subtask?.displayResult?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    /// Состояние пишется словом; цвет только у самого слова.
    var tint: Color {
        switch stateKey {
        case "accepted": .tfGreen
        case "active": .tfBlue
        case "review": .tfPurple
        case "blocked", "returned": .tfOrange
        case "ready": .tfTeal
        default: .tfDim
        }
    }
}

/// Данные полотна: план, подзадачи и правки. Общие у окна в карточке и
/// полноэкранного рабочего стола.
@MainActor @Observable
final class CoordinationBoardModel {
    /// Карточка уже держит один снимок плана — окно плана берёт его же,
    /// чтобы не грузить тот же план вторым запросом.
    let planState: CollaborationPlanState
    var applying = false
    var errorMessage: String?
    /// Шаги дочерних карточек: в плане ветки у узлов чужие подзадачи.
    private var childSubtasks: [ApiSubtask] = []
    /// Изменения кода по веткам: своя карточка и дочерние. Пустые не показываем.
    var codeChanges: [TaskCodeChanges] = []
    /// Что сделали энричеры и эмбеддинги. Только для владельца.
    var context: TaskContextObservability?
    private var codeChangesLoadedAt: Date?
    private let api = APIClient()

    /// Карточка ветки показывает свои шаги из общего снимка.
    var focusTaskID: String?

    convenience init() {
        self.init(planState: CollaborationPlanState())
    }

    init(planState: CollaborationPlanState, focusTaskID: String? = nil) {
        self.planState = planState
        self.focusTaskID = focusTaskID
    }

    /// Активный рабочий процесс: утверждённый, а до утверждения — черновик
    /// владельца. Второго старого «Плана совместной работы» в интерфейсе нет.
    var plan: ApiCollaborationPlan? { planState.plan ?? planState.draftPlan }

    var isDraft: Bool { planState.plan == nil && planState.draftPlan != nil }

    /// Что рисовать на полотне: у дочерней ветки — только её шаги из общего
    /// агрегата; собственный план карточки и план корня показываем целиком.
    var displayPlan: ApiCollaborationPlan? {
        guard let plan else { return nil }
        guard let focusTaskID, plan.branchTeam != nil else { return plan }
        return plan.focused(on: focusTaskID)
    }

    /// Менять структуру можно только в своём плане: узлы плана ветки живут
    /// в планах дочерних карточек.
    var ownsStructure: Bool {
        guard let plan else { return false }
        return plan.branchSnapshot == nil && plan.branchTeam == nil
    }

    func load(taskID: String, isOwner: Bool, reloadToken: Int = 0, force: Bool = false,
              focusChildID: String? = nil) async {
        await planState.load(taskID: taskID, reloadToken: reloadToken, force: force,
                             isOwner: isOwner, focusChildID: focusChildID)
        guard let plan, plan.branchTeam != nil else {
            childSubtasks = []
            return
        }
        let children = Set(plan.nodes.compactMap(\.taskId)).subtracting([taskID])
        var loaded: [ApiSubtask] = []
        for child in children.sorted() {
            if let steps = try? await api.subtasks(taskId: child) { loaded += steps }
        }
        if childSubtasks != loaded { childSubtasks = loaded }
    }

    /// Дифф считается на сервере дорого, поэтому не чаще раза в две минуты. Смотреть может владелец.
    func loadCodeChanges(taskID: String, force: Bool = false) async {
        if !force, let codeChangesLoadedAt, Date().timeIntervalSince(codeChangesLoadedAt) < 120 { return }
        codeChangesLoadedAt = Date()
        let children = Set(plan?.nodes.compactMap(\.taskId) ?? []).subtracting([taskID]).sorted()
        var loaded: [TaskCodeChanges] = []
        for id in [taskID] + children {
            if let changes = try? await api.taskCodeChanges(taskID: id), !changes.isEmpty { loaded.append(changes) }
        }
        if codeChanges != loaded { codeChanges = loaded }
    }

    func loadContext(taskID: String) async {
        if let fresh = try? await api.taskContextObservability(taskId: taskID), context != fresh { context = fresh }
    }

    func cardTitle(_ taskID: String) -> String? {
        plan?.nodes.first { $0.taskId == taskID }?.taskTitle
    }

    func stage(_ slot: String) -> CoordinationStage? {
        guard let plan, let node = plan.nodes.first(where: { $0.slotKey == slot }) else { return nil }
        return stage(for: node, in: plan)
    }

    /// Этапы в порядке полотна: сверху вниз, слева направо.
    var orderedStages: [CoordinationStage] {
        guard let plan else { return [] }
        return CoordinationBoard.levels(of: plan).flatMap { $0 }.compactMap { stage($0) }
    }

    var pendingSlots: Set<String> { Set(orderedStages.filter(\.isPending).map(\.id)) }

    func roleTitle(_ key: String) -> String {
        planState.roleTitles[key] ?? key
    }

    var roleOptions: [PlanRoleOption] {
        var keys = Set(planState.roleTitles.keys)
        keys.formUnion(plan?.nodes.map(\.roleKey) ?? [])
        return keys.sorted().map { PlanRoleOption(key: $0, title: roleTitle($0)) }
    }

    /// Правка живого плана. Сервер сам заводит подзадачу нового этапа и запускает
    /// её, как только дождался предшественников.
    @discardableResult
    func apply(_ ops: [ApiPlanOp], taskID: String, isOwner: Bool) async -> Bool {
        guard let plan, !applying else { return false }
        applying = true
        errorMessage = nil
        defer { applying = false }
        do {
            try await api.applyCollaborationPlanOps(taskId: taskID, planId: plan.id, baseVersion: plan.version, ops: ops)
            await load(taskID: taskID, isOwner: isOwner, force: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            await load(taskID: taskID, isOwner: isOwner, force: true)
            return false
        }
    }

    /// Решение по предложению роли в черновике или живом процессе.
    @discardableResult
    func decideProposal(_ proposal: ApiPlanProposal, approve: Bool, taskID: String,
                        planID: String, isOwner: Bool) async -> String? {
        guard !applying else { return "Операция уже выполняется" }
        applying = true
        errorMessage = nil
        defer { applying = false }
        do {
            _ = try await api.decideCollaborationPlanProposal(taskId: taskID, planId: planID,
                                                               proposalId: proposal.id, approve: approve)
            await load(taskID: taskID, isOwner: isOwner, force: true)
            return nil
        } catch {
            errorMessage = error.localizedDescription
            return error.localizedDescription
        }
    }

    private func stage(for node: ApiCollaborationPlanNode, in plan: ApiCollaborationPlan) -> CoordinationStage {
        let sourcePlan = node.sourcePlanId ?? plan.id
        let sourceSlot = node.sourceSlotKey ?? node.slotKey
        let subtask = (planState.subtasks + childSubtasks)
            .first { $0.collaborationPlanId == sourcePlan && $0.planNodeKey == sourceSlot }
        let state = node.isSkipped
            ? "skipped"
            : node.executionState ?? WorkflowStepText.baseState(for: subtask, planStatus: plan.status)
        let untouched = subtask.map { !$0.done && $0.agentState == nil } ?? true
        return CoordinationStage(node: node, subtask: subtask, stateKey: state,
                                 isPending: !node.isSkipped && untouched && sourcePlan == plan.id)
    }
}

extension ApiCollaborationPlan {
    /// Срез общего плана ветки до шагов одной карточки.
    func focused(on taskID: String) -> ApiCollaborationPlan {
        let kept = nodes.filter { $0.taskId == taskID }
        let slots = Set(kept.map(\.slotKey))
        let keptEdges = edges.filter { slots.contains($0.fromSlotKey) && slots.contains($0.toSlotKey) }
        return ApiCollaborationPlan(id: id, taskId: self.taskId, revision: revision, status: status,
                                    profile: profile, rationale: rationale, nodes: kept, edges: keptEdges,
                                    version: version, pendingProposals: pendingProposals,
                                    branchSnapshot: branchSnapshot, branchRootTaskId: branchRootTaskId,
                                    branchTeam: branchTeam, branchCards: branchCards, pausedAt: pausedAt)
    }
}

/// Заголовок узла — само действие этапа, а не роль: на полотне видны
/// узлы процесса, исполнитель остаётся в шторке этапа.
extension CoordinationStage {
    var nodeTitle: String {
        if let title = subtask?.title.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
            return title
        }
        let expected = node.expectedResult.trimmingCharacters(in: .whitespacesAndNewlines)
        if !expected.isEmpty { return expected }
        return node.instructions ?? ""
    }
}

/// Полотно этапов: сверху вниз, параллельные рядом. Раскладку считает
/// `CoordinationBoard`, владелец меняет план, а не двигает карточки.
struct CoordinationBoardView: View {
    let plan: ApiCollaborationPlan
    let model: CoordinationBoardModel
    /// Показывать плюсы вставки этапа. `editable` = `canEdit`: для владельца
    /// на рабочем столе плана; без прав — только просмотр.
    let editable: Bool
    let onSelect: (String) -> Void
    let onAdd: (CoordinationBoard.StepPreset) -> Void
    /// Масштаб рабочего стола: владелец зумит полотно пальцами, а не
    /// двигает карточки; сдвиг и масштаб живут в родителе, чтобы кнопка
    /// «По размеру» возвращала и то и другое.
    @Binding var zoom: CGFloat
    @Binding var pan: CGSize
    /// Видимая область под верхней шапкой/статусом и краями окна — по ней
    /// считается «по размеру», чтобы верхний узел «Триггер» не прятался под шапку.
    var fitTopInset: CGFloat = 0
    var fitHorizontalInset: CGFloat = 0
    var fitBottomInset: CGFloat = 0
    /// Растёт, когда родитель просит вернуть весь план в окно.
    var fitRequest: Int = 0
    /// Последний рассчитанный вид «по размеру» — родитель по нему держит
    /// кнопку доступной/недоступной.
    var onFitTargetChange: (CoordinationBoard.Fit) -> Void = { _ in }

    @ScaledMetric(relativeTo: .body) private var cardHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = 240
    @State private var dragStart: CGSize?
    @State private var pinchStart: (zoom: CGFloat, pan: CGSize)?
    @State private var fitKey: String?

    private var metrics: CoordinationBoard.Metrics {
        CoordinationBoard.Metrics(cardWidth: cardWidth, cardHeight: cardHeight, columnGap: TFSpacing.md,
                                  levelGap: 44, plusSize: TFHitTarget.min)
    }

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let levels = CoordinationBoard.levels(of: plan)
            let canGrow = editable && CoordinationBoard.canGrow(plan)
            let layout = CoordinationBoard.layout(
                levels: levels, metrics: metrics, editable: canGrow,
                minWidth: max(0, viewport.width - TFSpacing.screenHorizontal * 2),
                trigger: true
            )
            let links = CoordinationBoard.visibleLinks(of: plan)
            let fit = CoordinationBoard.fit(
                size: layout.size, viewport: viewport,
                topInset: fitTopInset, horizontalInset: fitHorizontalInset, bottomInset: fitBottomInset
            )
            ZStack(alignment: .topLeading) {
                canvas(levels: levels, links: links, layout: layout)
                    .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .offset(x: pan.width, y: pan.height)
                if canGrow {
                    pluses(levels: levels, links: links, layout: layout, zoom: zoom, pan: pan)
                }
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(magnifyGesture(in: viewport))
            .onAppear { fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitRequest) { _, _ in applyFit(size: layout.size, viewport: viewport, animated: true) }
            .onChange(of: viewport) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: layout.size) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitTopInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitBottomInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitHorizontalInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fit) { _, newFit in onFitTargetChange(newFit) }
        }
        .accessibilityIdentifier("coord.board")
    }

    /// Первый кадр, смена размера окна и рост раскладки (сохранили этап) —
    /// план целиком по размеру. Размеры окна и полотна входят в ключ, чтобы
    /// превью и полный экран не перебивали вид друг друга, а новый нижний узел
    /// не оставался за границей вписанного вида.
    private func fitIfNeeded(size: CGSize, viewport: CGSize) {
        let key = "\(Int(viewport.width.rounded()))x\(Int(viewport.height.rounded())):\(Int(size.width.rounded()))x\(Int(size.height.rounded())):\(Int(fitTopInset.rounded())):\(Int(fitHorizontalInset.rounded())):\(Int(fitBottomInset.rounded()))"
        guard fitKey != key else { return }
        fitKey = key
        applyFit(size: size, viewport: viewport, animated: false)
    }

    private func applyFit(size: CGSize, viewport: CGSize, animated: Bool) {
        let fit = CoordinationBoard.fit(
            size: size, viewport: viewport,
            topInset: fitTopInset, horizontalInset: fitHorizontalInset, bottomInset: fitBottomInset
        )
        let update = {
            zoom = fit.zoom
            pan = fit.pan
        }
        if animated {
            withAnimation(.snappy(duration: 0.2)) { update() }
        } else {
            update()
        }
        onFitTargetChange(fit)
    }

    /// Полотно одним куском: узлы этапов и входной узел «Триггер».
    private func canvas(levels: [[String]], links: [CoordinationBoard.Link],
                        layout: CoordinationBoard.Layout) -> some View {
        ZStack(alignment: .topLeading) {
            if let trigger = layout.triggerCenter {
                CoordinationTriggerLinks(roots: layout.rootSlots, centers: layout.centers,
                                         triggerCenter: trigger, cardHeight: cardHeight)
                    .stroke(Color.tfDim.opacity(0.5), lineWidth: 1)
                triggerNode.position(trigger)
            }
            CoordinationLinks(links: links, centers: layout.centers, cardHeight: cardHeight)
                .stroke(Color.tfDim.opacity(0.5), lineWidth: 1)
            ForEach(levels.flatMap { $0 }, id: \.self) { slot in
                if let stage = model.stage(slot), let center = layout.centers[slot] {
                    card(stage).position(center)
                }
            }
        }
    }

    private var triggerNode: some View {
        HStack(spacing: TFSpacing.sm) {
            Image(systemName: "bolt.fill")
                .tfTypeFont(size: 13, weight: .semibold)
                .foregroundStyle(Color.tfTeal)
                .frame(width: 24, height: 24)
                .background(Color.tfTeal.opacity(0.14), in: RoundedRectangle(cornerRadius: TFRadius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text("Триггер").tfText(.action).foregroundStyle(Color.tfText)
                Text("Запуск задачи").tfText(.caption).foregroundStyle(Color.tfSub)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TFSpacing.sm)
        .frame(width: CoordinationBoard.triggerSize.width, height: CoordinationBoard.triggerSize.height)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                .strokeBorder(Color.tfTeal.opacity(0.45), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coord.trigger")
    }

    private func card(_ stage: CoordinationStage) -> some View {
        Button { onSelect(stage.id) } label: {
            HStack(spacing: TFSpacing.sm) {
                Image(systemName: stage.isDone ? "checkmark" : "gearshape.fill")
                    .tfTypeFont(size: 13, weight: .semibold)
                    .foregroundStyle(stage.tint)
                    .frame(width: 24, height: 24)
                    .background(stage.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: TFRadius.sm, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(stage.nodeTitle)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(stage.label)
                        .tfText(.caption)
                        .foregroundStyle(stage.tint)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, TFSpacing.sm)
            .frame(width: cardWidth, height: cardHeight, alignment: .leading)
            .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .strokeBorder(stage.isActive ? stage.tint.opacity(0.7) : Color.tfDim.opacity(0.25),
                                  lineWidth: stage.isActive ? 1.5 : 1)
            }
            .opacity(stage.isSkipped ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coord.node.\(stage.id)")
    }

    /// Плюсы не масштабируются вместе с полотном: их зона нажатия всегда 44×44
    /// в координатах экрана, поэтому после зума вниз она не тает.
    @ViewBuilder
    private func pluses(levels: [[String]], links: [CoordinationBoard.Link],
                        layout: CoordinationBoard.Layout, zoom: CGFloat, pan: CGSize) -> some View {
        let pending = model.pendingSlots
        let levelOf = levels.enumerated().reduce(into: [String: Int]()) { result, entry in
            for slot in entry.element { result[slot] = entry.offset }
        }
        // Вставить можно только перед неначатым этапом и только между
        // соседними уровнями: у длинной связи середина попала бы на карточку.
        ForEach(links.filter { pending.contains($0.to) && levelOf[$0.to] == (levelOf[$0.from] ?? -2) + 1 }, id: \.self) { link in
            if let from = layout.centers[link.from], let to = layout.centers[link.to] {
                plus(label: "Вставить этап между") {
                    onAdd(CoordinationBoard.insert(between: link.from, and: link.to))
                }
                .position(screenPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2,
                                      zoom: zoom, pan: pan))
            }
        }
        ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
            if index < layout.besidePlus.count {
                plus(label: "Добавить параллельный этап") {
                    onAdd(CoordinationBoard.beside(level: level, in: plan, pending: pending))
                }
                .position(screenPoint(layout.besidePlus[index], zoom: zoom, pan: pan))
            }
        }
        if let end = layout.endPlus {
            plus(label: "Добавить этап в конец") { onAdd(CoordinationBoard.atEnd(of: plan)) }
                .position(screenPoint(end, zoom: zoom, pan: pan))
        }
    }

    private func screenPoint(x: CGFloat, y: CGFloat, zoom: CGFloat, pan: CGSize) -> CGPoint {
        CGPoint(x: pan.width + x * zoom, y: pan.height + y * zoom)
    }

    private func screenPoint(_ point: CGPoint, zoom: CGFloat, pan: CGSize) -> CGPoint {
        screenPoint(x: point.x, y: point.y, zoom: zoom, pan: pan)
    }

    private func plus(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .tfTypeFont(size: 14, weight: .semibold)
                .foregroundStyle(Color.tfText)
                .frame(width: 28, height: 28)
                .background(Color.tfCard2, in: Circle())
                .overlay { Circle().strokeBorder(Color.tfDim.opacity(0.45), lineWidth: 1) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.applying)
        .accessibilityLabel(label)
        .accessibilityIdentifier("coord.plus")
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard pinchStart == nil else { return }
                if dragStart == nil { dragStart = pan }
                let start = dragStart ?? pan
                pan = CGSize(width: start.width + value.translation.width,
                             height: start.height + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func magnifyGesture(in viewport: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                if pinchStart == nil { pinchStart = (zoom, pan) }
                guard let start = pinchStart else { return }
                let newZoom = min(2, max(0.35, start.zoom * value.magnification))
                let anchor = CGPoint(x: value.startAnchor.x * viewport.width,
                                     y: value.startAnchor.y * viewport.height)
                let ratio = newZoom / max(start.zoom, 0.001)
                pan = CGSize(width: anchor.x - (anchor.x - start.pan.width) * ratio,
                             height: anchor.y - (anchor.y - start.pan.height) * ratio)
                zoom = newZoom
            }
            .onEnded { _ in pinchStart = nil }
    }
}

/// Связи от входного узла «Триггер» к корневым этапам плана.
struct CoordinationTriggerLinks: Shape {
    let roots: [String]
    let centers: [String: CGPoint]
    let triggerCenter: CGPoint
    let cardHeight: CGFloat
    var triggerHeight: CGFloat = CoordinationBoard.triggerSize.height

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let start = CGPoint(x: triggerCenter.x, y: triggerCenter.y + triggerHeight / 2)
        for root in roots {
            guard let to = centers[root] else { continue }
            let end = CGPoint(x: to.x, y: to.y - cardHeight / 2)
            let bend = max(10, (end.y - start.y) / 2)
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: start.x, y: start.y + bend),
                          control2: CGPoint(x: end.x, y: end.y - bend))
        }
        return path
    }
}

/// Связи между этапами: плавная линия от низа карточки к верху следующей.
struct CoordinationLinks: Shape {
    let links: [CoordinationBoard.Link]
    let centers: [String: CGPoint]
    let cardHeight: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for link in links {
            guard let from = centers[link.from], let to = centers[link.to] else { continue }
            let start = CGPoint(x: from.x, y: from.y + cardHeight / 2)
            let end = CGPoint(x: to.x, y: to.y - cardHeight / 2)
            let bend = max(12, (end.y - start.y) / 2)
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: start.x, y: start.y + bend),
                          control2: CGPoint(x: end.x, y: end.y - bend))
        }
        return path
    }
}
