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

/// Один фон полотна для превью и полного экрана: глубокий тёмно-серый
/// тон карточек (Color.tfCardDeep следует настройке тона карточек) и сетка поверх.
struct WorkflowCanvasBackground: View {
    var body: some View {
        ZStack {
            Color.tfCardDeep
            WorkflowGridBackground()
        }
    }
}

/// Что открыто шторкой поверх полотна. Состояние живёт в `PlanWindowModel`,
/// поэтому перерисовка карточки или смена размера окна не закрывает редактор.
enum PlanWindowSheet: Identifiable, Equatable {
    case stage(String)
    /// У нового этапа свой стабильный UUID: id шторки не меняется от
    /// пересчёта подсказок о месте в графе.
    case add(id: UUID, preset: CoordinationBoard.StepPreset)

    var id: String {
        switch self {
        case .stage(let slot): "stage-\(slot)"
        case .add(let id, _): "add-\(id.uuidString)"
        }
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
    /// Открытая шторка этапа или редактора нового этапа — общая для превью
    /// и полного экрана. Живёт в модели, а не во вью, чтобы её не сбрасывала
    /// перерисовка строки карточки (владелец 17.12.2026: редактор закрывался
    /// сразу после нажатия на плюс).
    var sheet: PlanWindowSheet?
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

    private(set) var focusTaskID: String?
    var displayPlan: ApiCollaborationPlan? { board.displayPlan }
    var isDraft: Bool { board.isDraft }

    func resolution(for stage: CoordinationStage) -> APIClient.CoordinationResolution? {
        guard let id = stage.subtask?.id else { return nil }
        return resolutions[id]
    }

    /// Взять снимок плана у карточки: один план — один запрос на экран.
    func adopt(_ planState: CollaborationPlanState, focusTaskID: String? = nil) {
        self.focusTaskID = focusTaskID
        if board.planState === planState {
            board.focusTaskID = focusTaskID
            return
        }
        board = CoordinationBoardModel(planState: planState, focusTaskID: focusTaskID)
    }

    func load(taskID: String, isOwner: Bool, reloadToken: Int = 0, trigger: String,
              focusChildID: String? = nil) async {
        await runLoad(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken,
                      trigger: trigger, focusChildID: focusChildID, force: false)
    }

    func reload(taskID: String, isOwner: Bool, reloadToken: Int = 0, trigger: String,
                focusChildID: String? = nil) async {
        await runLoad(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken,
                      trigger: trigger, focusChildID: focusChildID, force: true)
    }

    private func runLoad(taskID: String, isOwner: Bool, reloadToken: Int,
                         trigger: String, focusChildID: String?, force: Bool) async {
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
            await self.board.load(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken,
                                  force: force, focusChildID: focusChildID)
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

/// Окно плана в карточке задачи: треть экрана, но то же живое полотно, что на
/// весь экран — двигать, зумить, открывать этап и добавлять узлы можно прямо
/// здесь. Разворот — только иконкой, тап по полотну его не открывает.
struct PlanWindowCard: View {
    let taskID: String
    var model: PlanWindowModel
    let allowsPlanChanges: () -> Bool
    /// Снимок плана карточки: окно не грузит тот же план вторым запросом.
    var planState: CollaborationPlanState? = nil
    var reloadToken: Int = 0
    var focusTaskID: String? = nil
    var limitExhausted: Bool = false

    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var isFullScreen = false
    @State private var collapsed = false
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    /// 260 pt — треть короткого экрана; от модели устройства не зависит,
    /// чтобы карточка не прыгала при прокрутке.
    private let previewHeight: CGFloat = 260

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var editable: Bool { isOwner && allowsPlanChanges() && model.board.ownsStructure }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID)):\(reloadToken)"
    }

    private var sheetBinding: Binding<PlanWindowSheet?> {
        Binding(
            get: { isFullScreen ? nil : model.sheet },
            set: { newValue in
                if model.sheet != newValue { model.sheet = newValue }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            if collapsed {
                collapsedRow
            } else {
                header
                ZStack(alignment: .bottomTrailing) {
                    WorkflowCanvasBackground()
                    if let plan = model.displayPlan {
                        CoordinationBoardView(
                            plan: plan, model: model.board, editable: editable,
                            onSelect: { model.sheet = .stage($0) },
                            onAdd: { model.sheet = .add(id: UUID(), preset: $0) },
                            zoom: $zoom, pan: $pan,
                            fitTopInset: TFSpacing.sm,
                            fitHorizontalInset: TFSpacing.sm,
                            fitBottomInset: TFSpacing.sm
                        )
                    } else if model.loaded {
                        Text("Рабочего процесса ещё нет")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, TFSpacing.screenHorizontal)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        TFLoading(.inline).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    expandButton
                        .padding(TFSpacing.sm)
                }
                .frame(height: previewHeight)
                .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                footer
            }
            if isOwner, let plan = model.plan, !(plan.pendingProposals ?? []).isEmpty {
                WorkflowProposalsPanel(taskID: taskID, plan: plan,
                                       model: model.board, isOwner: isOwner)
            }
            if limitExhausted {
                Text("Лимит доработок исчерпан")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfOrange)
            }
            if let message = model.displayError {
                TFErrorBanner(message)
            }
        }
        .task(id: loadTrigger) {
            guard scenePhase == .active else { return }
            if let planState { model.adopt(planState, focusTaskID: focusTaskID) }
            await model.load(taskID: taskID, isOwner: isOwner, reloadToken: reloadToken,
                             trigger: loadTrigger, focusChildID: focusTaskID)
        }
        .fullScreenCover(isPresented: $isFullScreen) {
            PlanWorkbenchSheet(taskID: taskID, model: model, editable: editable,
                               reloadToken: reloadToken, focusTaskID: focusTaskID)
        }
        .tfSheet(item: sheetBinding) { sheet in
            PlanWindowSheetContent(
                sheet: sheet, taskID: taskID, model: model, editable: editable,
                onOpenTaskControls: { model.sheet = nil }
            )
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
        .accessibilityLabel("Открыть рабочий процесс на весь экран")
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
            .accessibilityLabel("Свернуть рабочий процесс")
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
            if model.board.isDraft {
                Text("· черновик")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfOrange)
            }
            Spacer(minLength: 0)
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

/// Полноэкранный рабочий стол: граф на всё пространство, зум пальцами,
/// правка структуры плана — здесь же.
struct PlanWorkbenchSheet: View {
    let taskID: String
    var model: PlanWindowModel
    let editable: Bool
    var reloadToken: Int = 0
    var focusTaskID: String? = nil

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var showPauseConfirm = false
    @State private var pauseError: String?
    @State private var fitRequest = 0
    @State private var fitTarget: CoordinationBoard.Fit?
    /// Высота верхней служебной строки (прогресс/пауза и баннер ошибки),
    /// чтобы «по размеру» не ставило «Триггер» под неё.
    @State private var chromeHeight: CGFloat = 0

    /// Высота строки прогресса: кнопка-иконка 44 плюс вертикальные отступы.
    private let statusBarHeight: CGFloat = TFHitTarget.min + TFSpacing.xs * 2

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

    private var sheetBinding: Binding<PlanWindowSheet?> {
        Binding(
            get: { model.sheet },
            set: { newValue in
                if model.sheet != newValue { model.sheet = newValue }
            }
        )
    }

    private var atFit: Bool {
        guard let target = fitTarget else { return false }
        return abs(zoom - target.zoom) < 0.01
            && abs(pan.width - target.pan.width) < 0.5
            && abs(pan.height - target.pan.height) < 0.5
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WorkflowCanvasBackground()
                GeometryReader { screen in
                    let safeTop = screen.safeAreaInsets.top
                    let safeBottom = screen.safeAreaInsets.bottom
                    let currentChromeHeight = chromeHeight > 0 ? chromeHeight : statusBarHeight
                    let topInset = safeTop + currentChromeHeight + TFSpacing.xs
                    ScrollView(.vertical) {
                        ZStack(alignment: .top) {
                            if let plan = model.displayPlan {
                                CoordinationBoardView(
                                    plan: plan, model: model.board, editable: editable,
                                    onSelect: { model.sheet = .stage($0) },
                                    onAdd: { model.sheet = .add(id: UUID(), preset: $0) },
                                    zoom: $zoom, pan: $pan,
                                    fitTopInset: topInset,
                                    fitHorizontalInset: TFSpacing.screenHorizontal,
                                    fitBottomInset: safeBottom + TFSpacing.md,
                                    fitRequest: fitRequest,
                                    onFitTargetChange: { fitTarget = $0 }
                                )
                            } else if model.loaded {
                                VStack(spacing: 0) {
                                    Spacer().frame(height: topInset)
                                    TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                                                 text: "Рабочего процесса ещё нет",
                                                 description: "Этапы появятся здесь после запуска рабочего процесса.")
                                    Spacer(minLength: 0)
                                }
                            } else {
                                VStack(spacing: 0) {
                                    Spacer().frame(height: topInset)
                                    TFLoading(.inline).frame(maxWidth: .infinity)
                                    Spacer(minLength: 0)
                                }
                            }
                            VStack(spacing: 0) {
                                VStack(spacing: 0) {
                                    statusBar
                                    if let plan = model.plan, isOwner,
                                       !(plan.pendingProposals ?? []).isEmpty {
                                        WorkflowProposalsPanel(taskID: taskID, plan: plan,
                                                               model: model.board, isOwner: isOwner)
                                            .padding(.horizontal, TFSpacing.screenHorizontal)
                                            .padding(.bottom, TFSpacing.xs)
                                    }
                                    if let message = model.displayError ?? pauseError {
                                        TFErrorBanner(message, variant: .block)
                                            .padding(.horizontal, TFSpacing.screenHorizontal)
                                            .padding(.bottom, TFSpacing.xs)
                                    }
                                }
                                .padding(.top, safeTop)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chromeHeight = $0 }
                                Spacer(minLength: 0)
                            }
                        }
                        .frame(width: screen.size.width, height: screen.size.height)
                    }
                    .scrollDisabled(true)
                    .tfSoftTopScrollEdge()
                }
            }
            .ignoresSafeArea()
            .tint(Color.tfText)
            .hintAnchor(HintAnchorID.planWindowScreen)
            .tfNativeHeader("Рабочий процесс")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    TFIconButton("arrow.down.right.and.arrow.up.left", label: "Свернуть в превью") {
                        dismiss()
                    }
                    .accessibilityIdentifier("plan.collapse")
                }
                ToolbarItem(placement: .confirmationAction) {
                    TFIconButton("viewfinder", label: "По размеру") {
                        fitRequest += 1
                    }
                    .disabled(atFit)
                    .opacity(atFit ? 0.3 : 1)
                    .accessibilityIdentifier("plan.fit")
                }
            }
            .navigationDestination(for: AppRoute.self) { routeDestination($0) }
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
                                 reloadToken: reloadToken, trigger: loadTrigger,
                                 focusChildID: focusTaskID)
            }
        }
        .tfSheet(item: sheetBinding) { sheet in
            PlanWindowSheetContent(
                sheet: sheet, taskID: taskID, model: model, editable: editable,
                onOpenTaskControls: {
                    model.sheet = nil
                    dismiss()
                }
            )
        }
    }

    private var statusBar: some View {
        HStack(spacing: TFSpacing.sm) {
            let progress = MissionProgress.progress(slots: slots)
            Text(progress.total > 0 ? "\(progress.done) из \(progress.total)" : "Этапов нет")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .monospacedDigit()
            Text(model.board.isDraft ? "Черновик" : MissionProgress.status(slots: slots, paused: paused))
                .tfText(.meta)
                .foregroundStyle(model.board.isDraft || paused ? Color.tfOrange : Color.tfSub)
                .lineLimit(1)
            Spacer(minLength: 0)
            if editable, let plan = model.plan, plan.status == "approved",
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
        guard let plan = model.plan, plan.status == "approved" else { return }
        do {
            _ = try await APIClient().setCollaborationPlanPaused(taskId: taskID, planId: plan.id, paused: value)
            pauseError = nil
        } catch {
            pauseError = error.localizedDescription
        }
        await model.reload(taskID: taskID, isOwner: isOwner,
                           reloadToken: reloadToken, trigger: loadTrigger,
                           focusChildID: focusTaskID)
    }
}

/// Предложения ролей изменить рабочий процесс: одобрить или отклонить.
private struct WorkflowProposalsPanel: View {
    let taskID: String
    let plan: ApiCollaborationPlan?
    let model: CoordinationBoardModel
    let isOwner: Bool
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        if let plan, isOwner, let proposals = plan.pendingProposals, !proposals.isEmpty {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                ForEach(proposals) { proposal in
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text("\(proposal.actorName ?? "Роль") предлагает изменить рабочий процесс")
                            .tfText(.action)
                            .fontWeight(.semibold)
                            .foregroundStyle(Color.tfText)
                        ForEach(Array(proposal.ops.enumerated()), id: \.offset) { _, op in
                            Text(WorkflowStepText.describe(op, title: model.roleTitle))
                                .tfText(.caption)
                                .foregroundStyle(Color.tfSub)
                        }
                        if let reason = proposal.reason, !reason.isEmpty {
                            Text(reason).tfText(.caption).foregroundStyle(Color.tfSub)
                        }
                        HStack(spacing: TFSpacing.sm) {
                            Button("Одобрить") {
                                Task { await decide(proposal, approve: true, plan: plan) }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.tfGreen)
                            Button("Отклонить", role: .destructive) {
                                Task { await decide(proposal, approve: false, plan: plan) }
                            }
                            .buttonStyle(.bordered)
                        }
                        .controlSize(.small)
                        .disabled(busy)
                        .accessibilityIdentifier("plan-proposal")
                    }
                    .padding(TFSpacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.tfOrange.opacity(0.08), in: RoundedRectangle(cornerRadius: TFRadius.lg))
                    .accessibilityElement(children: .contain)
                }
                if let error { TFErrorBanner(error) }
            }
            .padding(.bottom, TFSpacing.xs)
        }
    }

    private func decide(_ proposal: ApiPlanProposal, approve: Bool, plan: ApiCollaborationPlan) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = await model.decideProposal(proposal, approve: approve, taskID: taskID,
                                           planID: plan.id, isOwner: isOwner)
    }
}

/// Содержимое шторки полотна: этап или редактор нового этапа. Одинаково
/// открывается из превью и из полного экрана — логика одна.
private struct PlanWindowSheetContent: View {
    let sheet: PlanWindowSheet
    let taskID: String
    let model: PlanWindowModel
    let editable: Bool
    let onOpenTaskControls: () -> Void

    @Environment(SessionStore.self) private var session

    private var isOwner: Bool { session.currentUser?.role == .owner }

    @ViewBuilder
    var body: some View {
        switch sheet {
        case .stage(let slot):
            CoordinationStageSheet(
                taskID: taskID, slot: slot, model: model.board, editable: editable,
                resolution: model.board.stage(slot).flatMap { model.resolution(for: $0) },
                compatible: model.compatible,
                onOpenTaskControls: onOpenTaskControls,
                onChanged: { Task { await model.reloadCauses(taskID: taskID) } }
            )
        case .add(_, let preset):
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
