import SwiftUI
import Observation

/// Клетчатое полотно рабочего процесса: стандартный тёмно-серый фон и шаг
/// сетки, чтобы на глаз читались расстояния между блоками.
struct WorkflowGridBackground: View {
    var step: CGFloat = 24

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += step
            }
            context.stroke(path, with: .color(Color.tfDim.opacity(0.12)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Данные окна плана в карточке: план этапов и разбор причин ожидания.
/// Одна модель на превью и на полноэкранный стол — переход не перезагружает
/// план и не теряет место (владелец 14.12.2026: окно — предпросмотр,
/// работать нужно на весь экран).
@MainActor @Observable
final class PlanWindowModel {
    private(set) var board = CoordinationBoardModel()
    /// Причины ожидания по подзадачам: одна строка на узел превью.
    /// Словарь, а не стор V2: экран больше не рисует граф по `subtask_id`.
    private(set) var resolutions: [String: APIClient.CoordinationResolution] = [:]
    private(set) var contractVersion: String?
    var loaded = false
    var error: String?
    @ObservationIgnored private var loadedTrigger: String?
    @ObservationIgnored private var inFlightLoad: (trigger: String, task: Task<Void, Never>)?

    private let api = APIClient()
    private static let expectedContractVersion = "2.0.0"

    var plan: ApiCollaborationPlan? { board.plan }
    var stages: [CoordinationStage] { board.orderedStages }
    var displayError: String? { error ?? board.errorMessage }
    var compatible: Bool {
        let version = contractVersion ?? resolutions.values.first?.contractVersion
        guard let version else { return true }
        return version == Self.expectedContractVersion
            && resolutions.values.allSatisfy { $0.contractVersion == Self.expectedContractVersion }
    }

    func resolution(for stage: CoordinationStage) -> APIClient.CoordinationResolution? {
        guard let id = stage.subtask?.id else { return nil }
        return resolutions[id]
    }

    /// Взять снимок плана у карточки: один план — один запрос на экран.
    func adopt(_ planState: CollaborationPlanState) {
        guard board.planState !== planState else { return }
        board = CoordinationBoardModel(planState: planState)
    }

    func load(taskID: String, isOwner: Bool, reloadToken: Int = 0, trigger: String) async {
        await runLoad(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken, trigger: trigger, force: false)
    }

    func reload(taskID: String, isOwner: Bool, reloadToken: Int = 0, trigger: String) async {
        await runLoad(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken, trigger: trigger, force: true)
    }

    private func runLoad(taskID: String, isOwner: Bool, reloadToken: Int,
                         trigger: String, force: Bool) async {
        if let inFlightLoad {
            if inFlightLoad.trigger == trigger, !force {
                await inFlightLoad.task.value
                return
            }
            await inFlightLoad.task.value
        }
        if !force, loadedTrigger == trigger { return }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.board.load(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken, force: force)
            await self.loadCauses(taskID: taskID)
            self.loaded = true
            self.loadedTrigger = trigger
        }
        inFlightLoad = (trigger, task)
        await task.value
        if inFlightLoad?.trigger == trigger { inFlightLoad = nil }
    }

    func reloadCauses(taskID: String) async {
        await loadCauses(taskID: taskID)
    }

    /// Только причины ожидания: правка плана уже перечитала сам план.
    private func loadCauses(taskID: String) async {
        do {
            let items = try await api.fetchTaskResolutions(taskId: taskID)
            resolutions = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            if let version = items.first?.contractVersion { contractVersion = version }
            error = nil
        } catch {
            // Причины ожидания — украшение, план важнее: держим последние.
            if resolutions.isEmpty { self.error = error.localizedDescription }
        }
    }

    @discardableResult
    func apply(_ ops: [ApiPlanOp], taskID: String, isOwner: Bool) async -> Bool {
        let ok = await board.apply(ops, taskID: taskID, isOwner: isOwner)
        await loadCauses(taskID: taskID)
        return ok
    }

    /// Для формы шага: `nil` — сохранено, строка — причина, почему нет.
    func applyResult(_ ops: [ApiPlanOp], taskID: String, isOwner: Bool) async -> String? {
        let ok = await apply(ops, taskID: taskID, isOwner: isOwner)
        guard !ok else { return nil }
        return board.errorMessage ?? "Не удалось сохранить изменения"
    }
}

/// Окно плана в карточке задачи: треть экрана, компактные узлы ролей и
/// связи между ними. Это предпросмотр — работа идёт на весь экран.
struct PlanWindowCard: View {
    let taskID: String
    var model: PlanWindowModel
    let allowsPlanChanges: Bool
    /// Снимок плана карточки: окно не грузит тот же план вторым запросом.
    var planState: CollaborationPlanState? = nil
    var reloadToken: Int = 0

    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var isFullScreen = false
    @State private var collapsed = false
    /// 260 pt — треть короткого экрана; от модели устройства не зависит,
    /// чтобы карточка не прыгала при прокрутке.
    private let previewHeight: CGFloat = 260

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var editable: Bool { isOwner && allowsPlanChanges && model.board.ownsStructure }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID)):\(reloadToken)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if collapsed {
                collapsedRow
            } else {
                header
                ZStack(alignment: .bottomTrailing) {
                    PlanMiniCanvas(model: model)
                        .frame(height: previewHeight)
                        .background {
                            ZStack {
                                Color.tfCard
                                WorkflowGridBackground()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                        .onTapGesture { isFullScreen = true }
                    expandButton
                        .padding(TFSpacing.sm)
                }
                footer
            }
            if let message = model.displayError {
                TFErrorBanner(message)
            }
        }
        .task(id: loadTrigger) {
            guard scenePhase == .active else { return }
            if let planState { model.adopt(planState) }
            await model.load(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken, trigger: loadTrigger)
        }
        .fullScreenCover(isPresented: $isFullScreen) {
            PlanWorkbenchSheet(taskID: taskID, model: model, editable: editable,
                               reloadToken: reloadToken)
        }
        .accessibilityIdentifier("card.plan.window")
        .hintAnchor(HintAnchorID.planWindow)
    }

    /// Развернуть на весь экран: сразу рабочий стол с графом, без шторки.
    private var expandButton: some View {
        Button { isFullScreen = true } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .tfText(.action)
                .foregroundStyle(Color.tfText)
                .frame(width: 32, height: 32)
                .background(.regularMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Открыть план на весь экран")
        .accessibilityIdentifier("card.plan.expand")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
            TFPlainSectionTitle("Рабочий процесс")
            Spacer(minLength: 0)
            Button {
                withAnimation(.snappy(duration: 0.2)) { collapsed = true }
            } label: {
                Image(systemName: "chevron.up").tfText(.meta).foregroundStyle(Color.tfSub)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Свернуть план")
        }
    }

    private var collapsedRow: some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { collapsed = false }
        } label: {
            HStack(spacing: TFSpacing.sm) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                Text("Рабочий процесс").tfText(.action).foregroundStyle(Color.tfText)
                Spacer(minLength: 0)
                Text(progressText).tfText(.meta).foregroundStyle(Color.tfSub).monospacedDigit()
                Image(systemName: "chevron.down").tfText(.meta).foregroundStyle(Color.tfSub)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("card.plan.collapsed")
    }

    private var footer: some View {
        HStack(spacing: TFSpacing.sm) {
            Text(progressText).tfText(.meta).foregroundStyle(Color.tfSub).monospacedDigit()
            if let waiting = model.stages.first(where: \.needsOwner) {
                Text("· ждёт вас: \(waiting.nodeTitle)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfOrange)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button("Весь экран") { isFullScreen = true }
                .buttonStyle(.plain)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .accessibilityIdentifier("card.plan.fullscreen")
        }
    }

    private var progressText: String {
        let progress = MissionProgress.progress(slots: model.stages.map {
            MissionProgress.Slot(key: $0.id, roleKey: $0.node.roleKey, isDone: $0.isDone,
                                 isActive: $0.isActive, needsOwner: $0.needsOwner, isSkipped: $0.isSkipped)
        })
        guard progress.total > 0 else { return "Этапов нет" }
        return "\(progress.done) из \(progress.total)"
    }
}

/// Компактное полотно превью: та же раскладка уровней, что на рабочем столе,
/// только узлы мелкие и масштаб подобран под ширину окна — чтобы треть
/// экрана показывала план целиком, а не левый край.
private struct PlanMiniCanvas: View {
    let model: PlanWindowModel

    private var metrics: CoordinationBoard.Metrics {
        CoordinationBoard.Metrics(cardWidth: 132, cardHeight: 44, columnGap: TFSpacing.sm,
                                  levelGap: 26, plusSize: 0)
    }

    var body: some View {
        GeometryReader { proxy in
            let levels = model.plan.map { CoordinationBoard.levels(of: $0) } ?? []
            let layout = CoordinationBoard.layout(levels: levels, metrics: metrics, editable: false,
                                                  minWidth: max(0, proxy.size.width), trigger: true)
            let links = model.plan.map { CoordinationBoard.visibleLinks(of: $0) } ?? []
            // План выше окна — не обрезаем, а ужимаем: превью показывает
            // весь план, детали читаются на весь экран.
            let free = CGSize(width: proxy.size.width, height: proxy.size.height)
            let scale = CoordinationBoard.previewScale(size: layout.size, free: free)
            ZStack(alignment: .topLeading) {
                if let trigger = layout.triggerCenter {
                    CoordinationTriggerLinks(roots: layout.rootSlots, centers: layout.centers,
                                             triggerCenter: trigger, cardHeight: metrics.cardHeight)
                        .stroke(Color.tfDim.opacity(0.5), lineWidth: 1)
                    miniTrigger.position(trigger)
                }
                CoordinationLinks(links: links, centers: layout.centers, cardHeight: metrics.cardHeight)
                    .stroke(Color.tfDim.opacity(0.5), lineWidth: 1)
                ForEach(levels.flatMap { $0 }, id: \.self) { slot in
                    if let stage = model.board.stage(slot), let center = layout.centers[slot] {
                        node(stage).position(center)
                    }
                }
            }
            .frame(width: layout.size.width, height: layout.size.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: layout.size.width * scale, height: layout.size.height * scale,
                   alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .padding(TFSpacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Превью рабочего процесса")
    }

    private var miniTrigger: some View {
        HStack(spacing: TFSpacing.xs) {
            Image(systemName: "bolt.fill")
                .tfTypeFont(size: 10, weight: .semibold)
                .foregroundStyle(Color.tfTeal)
            Text("Триггер")
                .tfText(.caption)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TFSpacing.xs)
        .frame(width: CoordinationBoard.triggerSize.width, height: CoordinationBoard.triggerSize.height,
               alignment: .leading)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
                .strokeBorder(Color.tfTeal.opacity(0.45), lineWidth: 1)
        }
    }

    private func node(_ stage: CoordinationStage) -> some View {
        HStack(alignment: .center, spacing: TFSpacing.xs) {
            Circle().fill(stage.tint).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 1) {
                Text(stage.nodeTitle)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(1)
                Text(waitingNote(stage))
                    .tfText(.caption)
                    .foregroundStyle(stage.tint)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TFSpacing.xs)
        .frame(width: metrics.cardWidth, height: metrics.cardHeight, alignment: .leading)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
                .strokeBorder(stage.isActive ? stage.tint.opacity(0.75) : stage.tint.opacity(0.45),
                              lineWidth: stage.isActive ? 1.5 : 1)
        }
    }

    /// Причина ожидания одной строкой — то, чего не хватало цвету узла.
    private func waitingNote(_ stage: CoordinationStage) -> String {
        if stage.isDone { return "готово" }
        if stage.isSkipped { return "пропущен" }
        if let r = model.resolution(for: stage) { return r.displayStatus.lowercased() }
        return stage.label.lowercased()
    }
}

/// Полноэкранный рабочий стол: граф на всё пространство, зум пальцами,
/// правка структуры плана — здесь же.
struct PlanWorkbenchSheet: View {
    let taskID: String
    var model: PlanWindowModel
    let editable: Bool
    var reloadToken: Int = 0

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize(width: TFSpacing.screenHorizontal, height: TFSpacing.md)
    @State private var sheet: Sheet?
    @State private var showPauseConfirm = false
    @State private var pauseError: String?

    private enum Sheet: Identifiable {
        case stage(String)
        case add(CoordinationBoard.StepPreset)
        var id: String {
            switch self {
            case .stage(let slot): "stage-\(slot)"
            case .add(let preset): "add-\(preset.after)-\(preset.before)"
            }
        }
    }

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var paused: Bool { model.plan?.pausedAt != nil }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID)):\(reloadToken)"
    }
    private var slots: [MissionProgress.Slot] {
        model.stages.map {
            MissionProgress.Slot(key: $0.id, roleKey: $0.node.roleKey, isDone: $0.isDone,
                                 isActive: $0.isActive, needsOwner: $0.needsOwner, isSkipped: $0.isSkipped)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusBar
                if let message = model.displayError ?? pauseError {
                    TFErrorBanner(message, variant: .block)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.bottom, TFSpacing.xs)
                }
                if let plan = model.plan {
                    CoordinationBoardView(plan: plan, model: model.board, editable: editable,
                                          onSelect: { sheet = .stage($0) },
                                          onAdd: { sheet = .add($0) },
                                          zoom: $zoom, pan: $pan)
                } else if model.loaded {
                    TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                                 text: "Нет утверждённого плана",
                                 description: "Этапы появятся здесь после утверждения плана.")
                    Spacer()
                } else {
                    TFLoading(.inline).frame(maxWidth: .infinity)
                    Spacer()
                }
            }
            .tfScreenBackground(Color.tfCard)
            .background(Color.tfCard.ignoresSafeArea())
            .toolbarBackground(Color.tfCard, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .tint(Color.tfText)
            .hintAnchor(HintAnchorID.planWindowScreen)
            .tfNativeHeader("Рабочий процесс")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("По размеру") {
                        withAnimation(.snappy(duration: 0.2)) {
                            zoom = 1
                            pan = CGSize(width: TFSpacing.screenHorizontal, height: TFSpacing.md)
                        }
                    }
                    .disabled(abs(zoom - 1) < 0.01
                        && abs(pan.width - TFSpacing.screenHorizontal) < 0.5
                        && abs(pan.height - TFSpacing.md) < 0.5)
                }
            }
            .navigationDestination(for: AppRoute.self) { routeDestination($0) }
            .tfSheet(item: $sheet) { sheetView($0) }
            .confirmationDialog("Поставить миссию на паузу?", isPresented: $showPauseConfirm,
                                titleVisibility: .visible) {
                Button("На паузу", role: .destructive) {
                    Task { await setPaused(true) }
                }
            } message: {
                Text("Идущие этапы будут прерваны, новые не стартуют. Сделанное сохранится.")
            }
            .task(id: loadTrigger) {
                guard scenePhase == .active else { return }
                await model.load(taskID: taskID, isOwner: isOwner,
                                 reloadToken: reloadToken, trigger: loadTrigger)
            }
        }
        .background(Color.tfCard.ignoresSafeArea())
        .tfWorkflowNoTopScrollEdge()
    }

    private var statusBar: some View {
        HStack(spacing: TFSpacing.sm) {
            let progress = MissionProgress.progress(slots: slots)
            Text(progress.total > 0 ? "\(progress.done) из \(progress.total)" : "Этапов нет")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .monospacedDigit()
            Text(MissionProgress.status(slots: slots, paused: paused))
                .tfText(.meta)
                .foregroundStyle(paused ? Color.tfOrange : Color.tfSub)
                .lineLimit(1)
            Spacer(minLength: 0)
            if editable, model.plan != nil,
               MissionProgress.canPause(slots: slots, paused: paused) {
                TFIconButton(paused ? "play.fill" : "pause.fill",
                             label: paused ? "Продолжить миссию" : "Поставить на паузу") {
                    if paused {
                        Task { await setPaused(false) }
                    } else {
                        showPauseConfirm = true
                    }
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.vertical, TFSpacing.xs)
    }

    private func setPaused(_ value: Bool) async {
        guard let plan = model.plan else { return }
        do {
            _ = try await APIClient().setCollaborationPlanPaused(taskId: taskID, planId: plan.id, paused: value)
            pauseError = nil
        } catch {
            pauseError = error.localizedDescription
        }
        await model.reload(taskID: taskID, isOwner: isOwner,
                           reloadToken: reloadToken, trigger: loadTrigger)
    }

    @ViewBuilder
    private func sheetView(_ sheet: Sheet) -> some View {
        switch sheet {
        case .stage(let slot):
            CoordinationStageSheet(
                taskID: taskID, slot: slot, model: model.board, editable: editable,
                resolution: model.board.stage(slot).flatMap { model.resolution(for: $0) },
                compatible: model.compatible,
                onOpenTaskControls: { dismiss() },
                onChanged: { Task { await model.reloadCauses(taskID: taskID) } }
            )
        case .add(let preset):
            if let plan = model.plan {
                PlanStepEditorSheet(
                    mode: .add, plan: plan, roles: model.board.roleOptions,
                    pendingSlots: model.board.pendingSlots,
                    roleTitle: model.board.roleTitle(_:),
                    onSave: { op in
                        await model.applyResult([op], taskID: taskID, isOwner: isOwner)
                    },
                    preset: preset
                )
            }
        }
    }
}

private extension View {
    /// Полноэкранное полотно не подменяет верхнюю кромку системным
    /// затуханием: узлы должны быть видны целиком сразу под шапкой.
    @ViewBuilder
    func tfWorkflowNoTopScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(true, for: .top)
        } else {
            self
        }
    }
}
