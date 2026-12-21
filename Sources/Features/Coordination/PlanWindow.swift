import SwiftUI
import Observation
import WebKit

/// Фон полотна для превью и полного экрана: глубокий тёмно-серый тон
/// карточек (Color.tfCardDeep следует настройке тона карточек).
/// Сетка живёт внутри канваса (`WorkflowGridBackground` в DesignSystem/Graph).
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

    /// Рёбра активного графа с условием перехода и артефактом — для
    /// конструктора полотна (образец WorkflowBlueprint).
    var canvasEdgeDefs: [(from: String, to: String, when: String, artifactKey: String?)] {
        if factory.runActive, let detail = factory.detail {
            return detail.edges.map { ($0.fromNodeKey, $0.toNodeKey, $0.when, $0.artifactKey) }
        }
        if let template = factory.template {
            return (template.edges ?? []).map { ($0.from, $0.to, $0.when, $0.artifactKey) }
        }
        if let detail = factory.detail {
            return detail.edges.map { ($0.fromNodeKey, $0.toNodeKey, $0.when, $0.artifactKey) }
        }
        return []
    }

    var canvasEdges: [CoordinationBoard.Link] {
        canvasEdgeDefs.map { CoordinationBoard.Link(from: $0.from, to: $0.to) }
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
    /// Сырой статус отдаётся рядом с подписью: цвет берётся из общей палитры
    /// `WorkflowStatusStyle`, а не пересчитывается по русской подписи.
    func runInfo(for key: String) -> (status: String?, label: String?, error: String?, output: JSONValue?, artifacts: [ApiFactoryArtifact]) {
        guard let run = latestNodeRuns[key] else { return (nil, nil, nil, nil, []) }
        let node = WorkflowCanvasNode(key: key, title: "", kind: nil, status: run.status)
        let artifacts = (factory.detail?.artifacts ?? []).filter { $0.nodeKey == key }
        return (run.status, node.stateLabel, run.error, run.output, artifacts)
    }

    private static func configDict(_ value: JSONValue) -> [String: JSONValue] {
        if case .object(let dict) = value { return dict }
        return [:]
    }

    /// Добавить узел в конец графа или после выбранного узла (с разрывом
    /// одиночной исходящей связи, как в конструкторе полотна).
    /// Сохраняется новой версией шаблона.
    func addNode(key: String, title: String, kind: FactoryNodeKind,
                 config: [String: JSONValue], after: String?) async -> String? {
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
        if let after, kind != .trigger,
           factory.template?.nodes.contains(where: { $0.key == after }) == true {
            ops.append(.object([
                "op": .string("add_edge"),
                "edge": .object([
                    "from": .string(after),
                    "to": .string(key),
                    "when": .string("on_success"),
                ]),
            ]))
            let outgoing = (factory.template?.edges ?? []).filter { $0.from == after }
            if outgoing.count == 1, let successor = outgoing.first, successor.to != key {
                ops.append(.object([
                    "op": .string("add_edge"),
                    "edge": .object([
                        "from": .string(key),
                        "to": .string(successor.to),
                        "when": .string("on_success"),
                    ]),
                ]))
                ops.append(.object([
                    "op": .string("remove_edge"),
                    "from": .string(after),
                    "to": .string(successor.to),
                ]))
            }
        }
        return await factory.applyOps(ops, taskID: taskID)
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
        if factory.template?.nodes.first(where: { $0.key == key })?.kind == .trigger {
            return "Триггер удалить нельзя: это точка входа графа."
        }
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
    @State private var confirmBlank = false
    @State private var showEdges = false
    /// Узел, с которого VoiceOver начал соединение: форма связей откроется
    /// с подставленным источником.
    @State private var connectSource = ""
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

    /// Тот же вид графа, что у редактора, для общей проверки соединений
    /// (`BlueprintRules.connectProblem`): правила одни на все поверхности.
    private var blueprintNodes: [BlueprintNode] {
        nodes.map {
            BlueprintNode(key: $0.key, title: $0.title, kind: $0.kind ?? .worker,
                          config: [:], position: .zero, status: $0.status)
        }
    }

    private var blueprintEdges: [BlueprintEdge] {
        model.canvasEdgeDefs.map {
            BlueprintEdge(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
        }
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
                    if !nodes.isEmpty {
                        WorkflowGraphCanvas(
                            nodes: nodes, edges: model.canvasEdges, editable: editable,
                            onSelect: { model.sheet = .stage($0) },
                            onAdd: { model.sheet = .add(id: UUID(), preset: $0) },
                            zoom: $zoom, pan: $pan,
                            fitTopInset: TFSpacing.sm,
                            fitHorizontalInset: TFSpacing.sm,
                            fitBottomInset: TFSpacing.sm,
                            horizontalChrome: true,
                            onRequestConnect: editable ? { key in
                                connectSource = key
                                showEdges = true
                            } : nil
                        )
                    } else if model.loaded {
                        VStack(spacing: TFSpacing.sm) {
                            Text("Рабочего процесса ещё нет. Выберите шаблон или импортируйте схему.")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfSub)
                                .multilineTextAlignment(.center)
                            if isOwner {
                                WorkflowChromeGroup {
                                    WorkflowChromeSegment(
                                        title: "Начать с пустого графа",
                                        symbol: "plus",
                                        identifier: "factory.blank.start",
                                        enabled: !creatingBlank
                                    ) {
                                        createBlank()
                                    }
                                }
                                .fixedSize()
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
            PlanWorkbenchSheet(taskID: taskID, model: model, editable: editable, onImport: { showImport = true })
        }
        .tfSheet(isPresented: $showImport) {
            FactoryImportSheet { text in
                await model.factory.importSchema(text, taskID: taskID)
            }
        }
        .tfSheet(isPresented: $showEdges) {
            edgesSheet
        }
        .confirmationDialog("Создать пустой граф?", isPresented: $confirmBlank, titleVisibility: .visible) {
            Button("Создать") { createBlank() }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Текущий граф заменится новым шаблоном с одним узлом «Триггер».")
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

    /// Верхние элементы управления: селектор шаблона своей группой над
    /// полотном, ниже одна панель действий [«Добавить этап» | «⋯»].
    /// Две явные команды вместо переключателя: подтверждение «стоп» не должно
    /// запустить новый процесс, если старый завершился, пока владелец читал
    /// вопрос.
    private func startRun() {
        Task { await model.factory.start(taskID: taskID) }
    }

    private func stopRun() {
        guard let run = model.factory.detail?.run else { return }
        Task { await model.factory.cancelRun(run, taskID: taskID) }
    }

    /// Новый пустой граф: один узел «Триггер». Держим занятость, пока сервер
    /// не ответит, чтобы меню не запускало создание дважды.
    private func createBlank() {
        guard !creatingBlank else { return }
        creatingBlank = true
        Task {
            _ = await model.factory.createBlankGraph(taskID: taskID)
            creatingBlank = false
        }
    }

    /// Единственный редактор связей: та же шторка, что на полотне запуска
    /// и в конструкторе. Вторых мест правки связей нет.
    private var edgesSheet: some View {
        WorkflowEdgesSheet(
            nodes: nodes.map { (key: $0.key, title: $0.title) },
            edges: model.canvasEdgeDefs.map {
                WorkflowEdgeItem(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
            },
            editable: editable,
            initialSource: connectSource,
            onConnect: { from, to, when in
                guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
                if let problem = BlueprintRules.connectProblem(
                    from: from, to: to, nodes: blueprintNodes, edges: blueprintEdges
                ) {
                    return problem
                }
                return await model.factory.applyOps(
                    [FactoryEdgeOps.add(from: from, to: to, when: when)], taskID: taskID
                )
            },
            onRemove: { edge in
                await model.factory.applyOps([FactoryEdgeOps.remove(from: edge.from, to: edge.to)], taskID: taskID)
            },
            onUpdateWhen: { edge, when in
                guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
                return await model.factory.applyOps([
                    FactoryEdgeOps.remove(from: edge.from, to: edge.to),
                    FactoryEdgeOps.add(from: edge.from, to: edge.to, when: when),
                ], taskID: taskID)
            },
            onClose: {
                showEdges = false
                connectSource = ""
            }
        )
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
                Text("\(WorkflowStatusStyle.nodesText(nodes.count)) · \(WorkflowStatusStyle.edgesText(model.canvasEdges.count)) · \(nodes.count) из \(BlueprintRules.maxNodes)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel("В графе \(WorkflowStatusStyle.nodesText(nodes.count)) и \(WorkflowStatusStyle.edgesText(model.canvasEdges.count)), лимит \(BlueprintRules.maxNodes)")
                if let waiting = nodes.first(where: \.needsOwner) {
                    Text("· ждёт вас: \(waiting.title)")
                        .tfText(.meta)
                        .foregroundStyle(WorkflowStatusStyle("blocked").tint)
                        .lineLimit(1)
                }
                if let status = model.factory.detail?.run.status, status == "waiting_owner" {
                    Text("· нужно одобрение")
                        .tfText(.meta)
                        .foregroundStyle(WorkflowStatusStyle("waiting_owner").tint)
                }
                Spacer(minLength: 0)
                if isOwner {
                    WorkflowRunControl(
                        runActive: model.factory.runActive,
                        canStart: !model.factory.runActive && model.factory.template != nil,
                        onStart: startRun,
                        onStop: stopRun
                    )
                }
                runControls
            }
        }
    }

    @ViewBuilder
    private var runControls: some View {
        if isOwner, let run = model.factory.detail?.run {
            if run.status == "waiting_owner" {
                WorkflowChromeGroup {
                    HStack(spacing: 0) {
                        WorkflowChromeSegment(title: "Отклонить",
                                              identifier: "factory.run.reject") {
                            Task { await model.factory.decide(run, approve: false, taskID: taskID) }
                        }
                        WorkflowChromeDivider(axis: .horizontal)
                        WorkflowChromeSegment(title: "Одобрить", identifier: "factory.run.approve",
                                              prominent: true, tint: Color.tfGreen) {
                            Task { await model.factory.decide(run, approve: true, taskID: taskID) }
                        }
                    }
                }
                .fixedSize()
            }
        }
    }

    private var progressText: String {
        let done = nodes.filter(\.isDone).count
        guard !nodes.isEmpty else { return "Этапов нет" }
        return "\(done) из \(nodes.count)"
    }
}

/// Полноэкранный конструктор рабочего процесса: по образцу WorkflowBlueprint
/// (шапка, полотно, стек соединений, панель редактирования). Старый экран
/// с плюсами и шторками заменён целиком.
struct PlanWorkbenchSheet: View {
    let taskID: String
    var model: PlanWindowModel
    let editable: Bool
    var onImport: (() -> Void)? = nil

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RealtimeClient.self) private var realtime
    @State private var creatingBlank = false
    @State private var confirmingBlank = false
    @State private var showReactFlow = false

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var loadTrigger: String {
        "\(taskID):\(scenePhase):\(realtime.revision(for: taskID))"
    }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }

    var body: some View {
        ZStack {
            Color.tfBackground.ignoresSafeArea()
            if model.loaded {
                if nodes.isEmpty {
                    ScrollView(.vertical) {
                        VStack(spacing: TFSpacing.sm) {
                            Spacer().frame(height: 80)
                            TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                                         text: "Рабочего процесса ещё нет",
                                         description: "Выберите шаблон, импортируйте схему или начните с пустого графа.")
                            if isOwner {
                                WorkflowChromeGroup {
                                    WorkflowChromeSegment(
                                        title: "Начать с пустого графа",
                                        symbol: "plus",
                                        identifier: "factory.blank.start",
                                        enabled: !creatingBlank
                                    ) {
                                        creatingBlank = true
                                        Task {
                                            _ = await model.factory.createBlankGraph(taskID: taskID)
                                            creatingBlank = false
                                        }
                                    }
                                }
                                .fixedSize()
                            }
                        }
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                    }
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        WorkflowBlueprintEditor(taskID: taskID, model: model, editable: editable)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            } else {
                TFLoading(.inline).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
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
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    graphMenuItems
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Ещё")
                .accessibilityHint("Шаблон, импорт, пустой граф, экспорт")
                .accessibilityIdentifier("graph.more")
            }
        }
        .tfSheet(isPresented: $showReactFlow) {
            NavigationStack {
                ReactFlowDemoView()
                    .navigationTitle("React Flow")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Закрыть") { showReactFlow = false }
                        }
                    }
            }
        }
        .confirmationDialog("Создать пустой граф?", isPresented: $confirmingBlank, titleVisibility: .visible) {
            Button("Создать") { Task { await model.factory.createBlankGraph(taskID: taskID) } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Текущий граф заменится новым шаблоном с одним узлом «Триггер».")
        }
        .task(id: loadTrigger) {
            guard scenePhase == .active else { return }
            await model.load(taskID: taskID, trigger: loadTrigger)
        }
    }
}

/// Пункты меню «⋯» на полном экране рабочего процесса.
private extension PlanWorkbenchSheet {
    @ViewBuilder
    var graphMenuItems: some View {
        Button("Попробовать React Flow", systemImage: "point.3.connected.trianglepath.dotted") {
            showReactFlow = true
        }
        if isOwner {
            Section("Шаблон") {
                ForEach(model.factory.publishedTemplates.latestBySlug) { template in
                    Button("\(template.name) · v\(template.version)") {
                        Task { await model.factory.chooseTemplate(template.slug) }
                    }
                    .disabled(model.factory.runActive)
                }
            }
            Divider()
            if let onImport {
                Button("Импорт схемы", systemImage: "square.and.arrow.down") { onImport() }
                    .disabled(model.factory.runActive)
            }
            Button("Создать пустой граф", systemImage: "rectangle.dashed") { confirmingBlank = true }
                .disabled(model.factory.runActive)
            if let exportText = model.factory.exportTemplateText, !exportText.isEmpty {
                ShareLink(item: exportText,
                          preview: SharePreview(model.factory.displayedTemplateName)) {
                    Label("Экспорт схемы", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

/// Отдельная песочница для оценки жестов React Flow на устройстве.
private struct ReactFlowDemoView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.loadHTMLString(Self.html, baseURL: URL(string: "https://esm.sh/"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    private static let html = #"""
    <!doctype html>
    <html lang="ru">
    <head>
      <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover">
      <link rel="stylesheet" href="https://esm.sh/@xyflow/react@12.8.4/dist/style.css">
      <style>
        * { box-sizing: border-box; }
        html, body, #root { width: 100%; height: 100%; margin: 0; background: #111116; color: white; font-family: -apple-system, sans-serif; }
        #loading { padding: 24px; color: #ddd; }
        #bar { position: absolute; z-index: 5; top: 10px; left: 10px; right: 10px; display: flex; gap: 8px; }
        button { border: 0; border-radius: 12px; background: #32323d; color: white; padding: 11px 14px; font-size: 15px; }
        .react-flow__node-default { background: #292a35; color: white; border: 1px solid #686a80; border-radius: 12px; padding: 14px; width: 150px; font-size: 14px; }
        .react-flow__handle { width: 14px; height: 14px; background: #aaa4ff; }
        .react-flow__edge-path { stroke: #aaa4ff; stroke-width: 2; }
        .react-flow__controls button { background: #32323d; fill: white; border: 0; border-bottom: 1px solid #555; border-radius: 0; padding: 6px; }
      </style>
    </head>
    <body>
      <div id="root"><div id="loading">Загружаем React Flow. Для первого открытия нужен интернет.</div></div>
      <script type="module">
        import React, { useCallback } from 'https://esm.sh/react@18.3.1';
        import { createRoot } from 'https://esm.sh/react-dom@18.3.1/client?deps=react@18.3.1';
        import { ReactFlow, Background, Controls, MiniMap, addEdge, useNodesState, useEdgesState } from 'https://esm.sh/@xyflow/react@12.8.4?deps=react@18.3.1,react-dom@18.3.1';
        const h = React.createElement;
        const initialNodes = [
          { id: '1', position: { x: 120, y: 0 }, data: { label: 'Начало' } },
          { id: '2', position: { x: 120, y: 110 }, data: { label: 'Исследование' } },
          { id: '3', position: { x: 0, y: 220 }, data: { label: 'Подготовка' } },
          { id: '4', position: { x: 240, y: 220 }, data: { label: 'Выполнение' } },
          { id: '5', position: { x: 120, y: 330 }, data: { label: 'Проверка' } }
        ];
        const initialEdges = [
          { id: 'e12', source: '1', target: '2' },
          { id: 'e23', source: '2', target: '3' },
          { id: 'e24', source: '2', target: '4' },
          { id: 'e35', source: '3', target: '5' },
          { id: 'e45', source: '4', target: '5' }
        ];
        function App() {
          const [nodes, setNodes, onNodesChange] = useNodesState(initialNodes);
          const [edges, setEdges, onEdgesChange] = useEdgesState(initialEdges);
          const onConnect = useCallback((connection) => setEdges((current) => addEdge(connection, current)), [setEdges]);
          const addNode = () => setNodes((current) => current.concat({ id: String(Date.now()), position: { x: 120, y: 450 }, data: { label: 'Новый этап' } }));
          const reset = () => { setNodes(initialNodes); setEdges(initialEdges); };
          return h(React.Fragment, null,
            h('div', { id: 'bar' }, h('button', { onClick: addNode }, '+ Узел'), h('button', { onClick: reset }, 'Сбросить')),
            h(ReactFlow, { nodes, edges, onNodesChange, onEdgesChange, onConnect, fitView: true, minZoom: 0.2, maxZoom: 2, deleteKeyCode: null },
              h(Background, { color: '#555', gap: 20 }), h(Controls, { showInteractive: false }), h(MiniMap, { pannable: true, zoomable: true })
            ));
        }
        createRoot(document.getElementById('root')).render(h(App));
      </script>
    </body>
    </html>
    """#
}

func factoryRunStatusTitle(_ status: String) -> String {
    // Один источник подписей: те же слова, что у узлов и полотна.
    WorkflowStatusStyle(status).label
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
                    status: info.status, statusLabel: info.label, statusError: info.error, output: info.output,
                    artifacts: info.artifacts, editable: editable, nodeKeys: model.canvasNodes.map(\.key),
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
