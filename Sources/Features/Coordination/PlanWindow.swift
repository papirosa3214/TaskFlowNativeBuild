import SwiftUI
import Observation

/// Точечная сетка полотна, как в n8n: точки едут вместе с графом
/// при панораме и зуме (рисуется внутри канваса, не под окном).
struct WorkflowGridBackground: View {
    var step: CGFloat = 24

    var body: some View {
        Canvas { context, size in
            var x: CGFloat = step / 2
            while x <= size.width {
                var y: CGFloat = step / 2
                while y <= size.height {
                    let dot = Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                    context.fill(dot, with: .color(Color.tfDim.opacity(0.2)))
                    y += step
                }
                x += step
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Фон полотна для превью и полного экрана: глубокий тёмно-серый тон
/// карточек (Color.tfCardDeep следует настройке тона карточек).
/// Сетка живёт внутри канваса (`WorkflowGridBackground` в полотне).
struct WorkflowCanvasBackground: View {
    var body: some View {
        Color.tfCardDeep
    }
}

/// Что открыто шторкой поверх полотна. Состояние живёт в `PlanWindowModel`,
/// поэтому перерисовка карточки или смена размера окна не закрывает редактор.
/// У нового узла свой стабильный UUID: id шторки не меняется от пересчёта
/// подсказок о месте в графе.
enum PlanWindowSheet: Identifiable, Equatable {
    case stage(String)
    case add(id: UUID, preset: CoordinationBoard.StepPreset)

    var id: String {
        switch self {
        case .stage(let slot): "stage-\(slot)"
        case .add(let id, _): "add-\(id.uuidString)"
        }
    }
}

/// Данные окна рабочего процесса в карточке: фабричный граф (шаблон или
/// снимок запущенного процесса) с видами узлов. Одна модель на превью
/// и на полноэкранный стол — переход не перезагружает граф и не теряет место.
/// Раньше источником был план совместной работы (`ApiCollaborationPlanNode`);
/// сервер перевёл новые запуски на фабрику (MAK-410), и полотно переехало
/// на те же узлы с видами.
@MainActor @Observable
final class PlanWindowModel {
    let factory = FactoryWorkflowModel()
    var sheet: PlanWindowSheet?
    private(set) var loaded = false
    private(set) var taskID: String?
    @ObservationIgnored private var loadedTrigger: String?
    @ObservationIgnored private var inFlightLoad: (trigger: String?, task: Task<Void, Never>)?

    var displayError: String? { factory.error }
    var runActive: Bool { factory.runActive }

    /// Загрузка — отдельной задачей: смена триггера (realtime revision)
    /// отменяет ожидание в `.task`, но не саму загрузку, иначе шаблон
    /// не успевает подгрузиться до отмены.
    func load(taskID: String, trigger: String? = nil) async {
        if let trigger, loadedTrigger == trigger, loaded { return }
        if let inFlight = inFlightLoad {
            await inFlight.task.value
            if inFlight.trigger == trigger, loaded { return }
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.taskID = taskID
            await self.factory.load(taskID: taskID)
            self.loaded = true
            self.loadedTrigger = trigger
        }
        inFlightLoad = (trigger, task)
        await task.value
        if inFlightLoad?.trigger == trigger { inFlightLoad = nil }
    }

    /// Последняя попытка по каждому узлу снимка запуска.
    private var latestNodeRuns: [String: ApiFactoryNodeRun] {
        var result: [String: ApiFactoryNodeRun] = [:]
        for run in factory.detail?.nodeRuns ?? [] where run.attempt >= (result[run.nodeKey]?.attempt ?? -1) {
            result[run.nodeKey] = run
        }
        return result
    }

    /// Узлы активного запуска — снимок; иначе шаблон (новый запуск покажет
    /// его же снимок); иначе последний завершённый запуск.
    var canvasNodes: [WorkflowCanvasNode] {
        let runs = latestNodeRuns
        if factory.runActive, let detail = factory.detail {
            return detail.nodes.map {
                WorkflowCanvasNode(key: $0.nodeKey, title: $0.title, kind: $0.kind,
                                   status: runs[$0.nodeKey]?.status ?? "queued")
            }
        }
        if let template = factory.template {
            let sameRun = factory.detail?.run.templateSlug == template.slug
            return template.nodes.map {
                WorkflowCanvasNode(key: $0.key, title: $0.title, kind: $0.kind,
                                   status: sameRun ? (runs[$0.key]?.status ?? "pending") : "pending")
            }
        }
        if let detail = factory.detail {
            return detail.nodes.map {
                WorkflowCanvasNode(key: $0.nodeKey, title: $0.title, kind: $0.kind,
                                   status: runs[$0.nodeKey]?.status ?? "pending")
            }
        }
        return []
    }

    var canvasEdges: [CoordinationBoard.Link] {
        if factory.runActive, let detail = factory.detail {
            return detail.edges.map { CoordinationBoard.Link(from: $0.fromNodeKey, to: $0.toNodeKey) }
        }
        if let template = factory.template {
            return (template.edges ?? []).map { CoordinationBoard.Link(from: $0.from, to: $0.to) }
        }
        if let detail = factory.detail {
            return detail.edges.map { CoordinationBoard.Link(from: $0.fromNodeKey, to: $0.toNodeKey) }
        }
        return []
    }

    /// Определение узла для шторки: название, вид, конфиг.
    func nodeDef(for key: String) -> (title: String, kind: FactoryNodeKind, config: [String: JSONValue])? {
        if let template = factory.template, let node = template.nodes.first(where: { $0.key == key }) {
            return (node.title, node.kind, Self.configDict(node.config))
        }
        if let detail = factory.detail, let node = detail.nodes.first(where: { $0.nodeKey == key }) {
            return (node.title, node.kind, Self.configDict(node.config))
        }
        return nil
    }

    /// Статус попытки, ошибка, выход и артефакты узла из снимка запуска.
    func runInfo(for key: String) -> (label: String?, error: String?, output: JSONValue?, artifacts: [ApiFactoryArtifact]) {
        guard let run = latestNodeRuns[key] else { return (nil, nil, nil, []) }
        let node = WorkflowCanvasNode(key: key, title: "", kind: nil, status: run.status)
        let artifacts = (factory.detail?.artifacts ?? []).filter { $0.nodeKey == key }
        return (node.stateLabel, run.error, run.output, artifacts)
    }

    private static func configDict(_ value: JSONValue) -> [String: JSONValue] {
        if case .object(let dict) = value { return dict }
        return [:]
    }

    /// Добавить узел по плюсу полотна: узел с видом и конфигом плюс рёбра
    /// из заготовки места. Сохраняется новой версией шаблона.
    func addNode(preset: CoordinationBoard.StepPreset, key: String, title: String,
                 kind: FactoryNodeKind, config: [String: JSONValue]) async -> String? {
        guard let taskID else { return "Задача ещё не загружена" }
        var ops: [JSONValue] = [.object([
            "op": .string("add_node"),
            "node": .object([
                "key": .string(key),
                "kind": .string(kind.rawValue),
                "title": .string(title),
                "config": .object(config),
                "output_contract": .object([:]),
            ]),
        ])]
        for from in preset.after {
            ops.append(.object(["op": .string("add_edge"),
                                "edge": .object(["from": .string(from), "to": .string(key), "when": .string("on_success")])]))
        }
        for to in preset.before {
            ops.append(.object(["op": .string("add_edge"),
                                "edge": .object(["from": .string(key), "to": .string(to), "when": .string("on_success")])]))
        }
        return await factory.applyOps(ops, taskID: taskID)
    }

    func updateNode(key: String, title: String, kind: FactoryNodeKind, config: [String: JSONValue]) async -> String? {
        guard let taskID else { return "Задача ещё не загружена" }
        let ops: [JSONValue] = [.object([
            "op": .string("update_node"),
            "key": .string(key),
            "patch": .object([
                "kind": .string(kind.rawValue),
                "title": .string(title),
                "config": .object(config),
            ]),
        ])]
        return await factory.applyOps(ops, taskID: taskID)
    }

    func removeNode(key: String) async -> String? {
        guard let taskID else { return "Задача ещё не загружена" }
        let ops: [JSONValue] = [.object(["op": .string("remove_node"), "key": .string(key)])]
        return await factory.applyOps(ops, taskID: taskID)
    }
}

/// Окно рабочего процесса в карточке задачи: полотно фабричного графа,
/// превью на треть экрана и полный экран — то же живое полотно.
struct PlanWindowCard: View {
    let taskID: String
    var model: PlanWindowModel
    let allowsPlanChanges: () -> Bool

    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var isFullScreen = false
    @State private var collapsed = false
    @State private var showImport = false
    @State private var creatingBlank = false
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    private let previewHeight: CGFloat = 260

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var editable: Bool {
        isOwner && allowsPlanChanges() && !model.factory.runActive && model.factory.template != nil
    }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID))"
    }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }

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
                if isOwner { controlsRow }
                ZStack(alignment: .bottomTrailing) {
                    WorkflowCanvasBackground()
                    if !nodes.isEmpty {
                        WorkflowGraphCanvas(
                            nodes: nodes, edges: model.canvasEdges, editable: editable,
                            onSelect: { model.sheet = .stage($0) },
                            onAdd: { model.sheet = .add(id: UUID(), preset: $0) },
                            zoom: $zoom, pan: $pan,
                            fitTopInset: TFSpacing.sm,
                            fitHorizontalInset: TFSpacing.sm,
                            fitBottomInset: TFSpacing.sm
                        )
                    } else if model.loaded {
                        VStack(spacing: TFSpacing.sm) {
                            Text("Рабочего процесса ещё нет. Выберите шаблон или импортируйте схему.")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfSub)
                                .multilineTextAlignment(.center)
                            if isOwner {
                                Button("Начать с пустого графа") {
                                    creatingBlank = true
                                    Task {
                                        _ = await model.factory.createBlankGraph(taskID: taskID)
                                        creatingBlank = false
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.tfRed)
                                .controlSize(.small)
                                .disabled(creatingBlank)
                                .accessibilityIdentifier("factory.blank.start")
                            }
                        }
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
            if let message = model.displayError {
                TFErrorBanner(message)
            }
        }
        .task(id: loadTrigger) {
            guard scenePhase == .active else { return }
            await model.load(taskID: taskID, trigger: loadTrigger)
        }
        .tfSheet(item: sheetBinding) { sheet in
            PlanWindowSheetContent(sheet: sheet, taskID: taskID, model: model, editable: editable)
        }
        // Полный экран — штатный пуш стека карточки, а не вложенная модалка:
        // внутри второй fullScreenCover шторка узла пересоздавала рабочий
        // стол на каждом кадре анимации (окно бесконечно дёргалось).
        .navigationDestination(isPresented: $isFullScreen) {
            PlanWorkbenchSheet(taskID: taskID, model: model, editable: editable)
        }
        .tfSheet(isPresented: $showImport) {
            FactoryImportSheet { text in
                await model.factory.importSchema(text, taskID: taskID)
            }
        }
        .accessibilityIdentifier("card.plan.window")
        .hintAnchor(HintAnchorID.planWindow)
    }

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

    private var controlsRow: some View {
        HStack(spacing: TFSpacing.sm) {
            Menu {
                ForEach(model.factory.publishedTemplates) { template in
                    Button("\(template.name) · v\(template.version)") {
                        Task { await model.factory.chooseTemplate(template.slug) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.factory.currentTemplateName)
                    Image(systemName: "chevron.down")
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .padding(.horizontal, TFSpacing.sm)
                .padding(.vertical, 6)
                .background(Color.tfCard2, in: Capsule())
            }
            .accessibilityIdentifier("factory.template.pick")
            Spacer(minLength: 0)
            TFIconButton("square.and.arrow.down", label: "Импорт схемы") {
                showImport = true
            }
            .accessibilityIdentifier("factory.import")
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
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(spacing: TFSpacing.sm) {
                Text(progressText).tfText(.meta).foregroundStyle(Color.tfSub).monospacedDigit()
                if let waiting = nodes.first(where: \.needsOwner) {
                    Text("· ждёт вас: \(waiting.title)")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfOrange)
                        .lineLimit(1)
                }
                if let status = model.factory.detail?.run.status, status == "waiting_owner" {
                    Text("· нужно одобрение")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfOrange)
                }
                Spacer(minLength: 0)
                runControls
            }
        }
    }

    @ViewBuilder
    private var runControls: some View {
        if isOwner, let run = model.factory.detail?.run {
            if run.status == "waiting_owner" {
                Button("Отклонить") { Task { await model.factory.decide(run, approve: false, taskID: taskID) } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("Одобрить") { Task { await model.factory.decide(run, approve: true, taskID: taskID) } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tfGreen)
                    .controlSize(.small)
            }
            if model.factory.runActive {
                Button("Отменить") { Task { await model.factory.cancelRun(run, taskID: taskID) } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        if isOwner, !model.factory.runActive, model.factory.template != nil {
            Button("Запустить «\(model.factory.currentTemplateName)»") {
                Task { await model.factory.start(taskID: taskID) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.tfRed)
            .controlSize(.small)
            .accessibilityIdentifier("factory.start")
        }
    }

    private var progressText: String {
        let done = nodes.filter(\.isDone).count
        guard !nodes.isEmpty else { return "Этапов нет" }
        return "\(done) из \(nodes.count)"
    }
}

/// Полноэкранный рабочий стол: граф на всё пространство, зум пальцами,
/// правка узлов — здесь же.
struct PlanWorkbenchSheet: View {
    let taskID: String
    var model: PlanWindowModel
    let editable: Bool

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @State private var fitRequest = 0
    @State private var fitTarget: CoordinationBoard.Fit?
    @State private var chromeHeight: CGFloat = 0
    @State private var creatingBlank = false

    private let statusBarHeight: CGFloat = TFHitTarget.min + TFSpacing.xs * 2
    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID))"
    }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }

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
        ZStack {
            WorkflowCanvasBackground()
                GeometryReader { screen in
                    let safeTop = screen.safeAreaInsets.top
                    let safeBottom = screen.safeAreaInsets.bottom
                    let currentChromeHeight = chromeHeight > 0 ? chromeHeight : statusBarHeight
                    let topInset = safeTop + currentChromeHeight + TFSpacing.xs
                    ScrollView(.vertical) {
                        ZStack(alignment: .top) {
                            if !nodes.isEmpty {
                                WorkflowGraphCanvas(
                                    nodes: nodes, edges: model.canvasEdges, editable: editable,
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
                                    VStack(spacing: TFSpacing.sm) {
                                        TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                                                     text: "Рабочего процесса ещё нет",
                                                     description: "Выберите шаблон, импортируйте схему или начните с пустого графа.")
                                        if isOwner {
                                            Button("Начать с пустого графа") {
                                                creatingBlank = true
                                                Task {
                                                    _ = await model.factory.createBlankGraph(taskID: taskID)
                                                    creatingBlank = false
                                                }
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(Color.tfRed)
                                            .controlSize(.small)
                                            .disabled(creatingBlank)
                                            .accessibilityIdentifier("factory.blank.start")
                                        }
                                    }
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
                                    if let message = model.displayError {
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
            .navigationBarBackButtonHidden(true)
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
            .task(id: loadTrigger) {
                guard scenePhase == .active else { return }
                await model.load(taskID: taskID, trigger: loadTrigger)
            }
            .tfSheet(item: sheetBinding) { sheet in
                PlanWindowSheetContent(sheet: sheet, taskID: taskID, model: model, editable: editable)
            }
    }

    private var statusBar: some View {
        HStack(spacing: TFSpacing.sm) {
            let done = nodes.filter(\.isDone).count
            Text(nodes.isEmpty ? "Этапов нет" : "\(done) из \(nodes.count)")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .monospacedDigit()
            if let status = model.factory.detail?.run.status {
                Text(factoryRunStatusTitle(status))
                    .tfText(.meta)
                    .foregroundStyle(status == "waiting_owner" ? Color.tfOrange : Color.tfSub)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if isOwner, let run = model.factory.detail?.run {
                if run.status == "waiting_owner" {
                    Button("Отклонить") { Task { await model.factory.decide(run, approve: false, taskID: taskID) } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("Одобрить") { Task { await model.factory.decide(run, approve: true, taskID: taskID) } }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.tfGreen)
                        .controlSize(.small)
                }
                if model.factory.runActive {
                    Button("Отменить") { Task { await model.factory.cancelRun(run, taskID: taskID) } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
            if isOwner, !model.factory.runActive, model.factory.template != nil {
                Button("Запустить") { Task { await model.factory.start(taskID: taskID) } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tfRed)
                    .controlSize(.small)
                    .accessibilityIdentifier("factory.start")
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .padding(.vertical, TFSpacing.xs)
    }
}

func factoryRunStatusTitle(_ status: String) -> String {
    switch status {
    case "queued": "В очереди"
    case "running": "В работе"
    case "blocked": "Заблокирован"
    case "waiting_owner": "Ждёт одобрения"
    case "succeeded": "Завершён"
    case "failed": "Ошибка"
    case "cancelled": "Отменён"
    default: status
    }
}

/// Содержимое шторки полотна: узел графа или редактор нового узла.
/// Одинаково открывается из превью и из полного экрана.
private struct PlanWindowSheetContent: View {
    let sheet: PlanWindowSheet
    let taskID: String
    let model: PlanWindowModel
    let editable: Bool

    @ViewBuilder
    var body: some View {
        switch sheet {
        case .stage(let key):
            if let def = model.nodeDef(for: key) {
                let info = model.runInfo(for: key)
                FactoryNodeSheet(
                    nodeKey: key, title: def.title, kind: def.kind, config: def.config,
                    statusLabel: info.label, statusError: info.error, output: info.output,
                    artifacts: info.artifacts, editable: editable,
                    onSave: { title, kind, config in
                        await model.updateNode(key: key, title: title, kind: kind, config: config)
                    },
                    onRemove: {
                        await model.removeNode(key: key)
                    }
                )
            } else {
                Text("Узел не найден").tfText(.meta).foregroundStyle(Color.tfSub)
            }
        case .add(_, let preset):
            let titles = Dictionary(model.canvasNodes.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
            FactoryAddNodeSheet(
                preset: preset,
                existingKeys: Set(model.canvasNodes.map(\.key)),
                afterTitles: preset.after.map { titles[$0] ?? $0 },
                beforeTitles: preset.before.map { titles[$0] ?? $0 },
                onSave: { key, title, kind, config in
                    await model.addNode(preset: preset, key: key, title: title, kind: kind, config: config)
                }
            )
        }
    }
}
