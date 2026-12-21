import SwiftUI

// Превью рабочего процесса в карточке задачи (вместо прежнего блока
// «Команда»/ганта), нативная шторка описания задачи и полноэкранное полотно
// графа с перетаскиванием узлов.

struct TaskPreviewNode: Identifiable, Equatable {
    let id: String
    let title: String
    let kind: FactoryNodeKind
}

struct TaskPreviewEdge: Equatable {
    let from: String
    let to: String
}

struct TaskPreviewWorkflow: Equatable {
    let templateName: String
    let nodes: [TaskPreviewNode]
    let edges: [TaskPreviewEdge]
    let doneCount: Int
}

enum TaskPreviewFormat {
    static let months = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]

    static func moscowCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        return calendar
    }

    static func dateFromStorage(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(raw.prefix(10)))
    }

    static func storageString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = moscowCalendar()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func timeString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = moscowCalendar()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func dueDate(for task: ApiTask) -> Date {
        let calendar = moscowCalendar()
        let today = TaskDay.startOfDay(Date(), timeZone: calendar.timeZone)
        guard let raw = task.dueDate, let day = dateFromStorage(raw) else {
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: today) ?? today
        }
        let parts = (task.startTime ?? "18:00").split(separator: ":")
        let hour = parts.first.flatMap { Int($0) } ?? 18
        let minute = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        return calendar.date(bySettingHour: max(0, min(23, hour)),
                             minute: max(0, min(59, minute)),
                             second: 0, of: day) ?? day
    }
}

// MARK: - Нативная шторка описания задачи

struct TaskDescriptionSheet: View {
    let task: ApiTask
    let onSaved: (ApiTask) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var notes: String
    @State private var expected: String
    @State private var due: Date
    @State private var saving = false
    @State private var error: String?

    private let api = APIClient()

    init(task: ApiTask, onSaved: @escaping (ApiTask) -> Void) {
        self.task = task
        self.onSaved = onSaved
        _title = State(initialValue: task.title)
        _notes = State(initialValue: task.description ?? "")
        _expected = State(initialValue: task.expectedResult ?? "")
        _due = State(initialValue: TaskPreviewFormat.dueDate(for: task))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Проблема / цель") {
                    TextField("Что нужно решить", text: $title, axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("task.description.title")
                }
                Section("Контекст") {
                    TextField("Что уже известно, где смотреть", text: $notes, axis: .vertical)
                        .lineLimit(4...10)
                        .accessibilityIdentifier("task.description.notes")
                }
                Section("Желаемый результат") {
                    TextField("Чем должен кончиться процесс", text: $expected, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("task.description.expected")
                }
                Section("Срок") {
                    DatePicker("Срок", selection: $due, displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("task.description.due")
                }
                if let error {
                    Section {
                        TFErrorBanner(error, variant: .block)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Задача")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }
                        .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("task.description.save")
                }
            }
            .tint(Color.tfText)
        }
        .accessibilityIdentifier("task.description.sheet")
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedExpected = expected.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields: [String: JSONValue] = [
            "title": .string(trimmedTitle),
            "description": trimmedNotes.isEmpty ? .null : .string(trimmedNotes),
            "expected_result": trimmedExpected.isEmpty ? .null : .string(trimmedExpected),
            "due_date": .string(TaskPreviewFormat.storageString(from: due)),
            "start_time": .string(TaskPreviewFormat.timeString(from: due)),
        ]
        do {
            let updated = try await api.patchTask(id: task.id, fields: fields)
            onSaved(updated)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Полноэкранное полотно графа

struct TaskWorkflowFullScreen: View {
    let taskID: String

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var model = PlanWindowModel()
    @State private var selectedKey = ""
    @State private var nodeSheetID: NodeSheetID?
    @State private var movedPositions: [String: CGPoint] = [:]
    @State private var showAddNode = false
    @State private var showImport = false
    @State private var showReactFlow = false
    @State private var showEdges = false
    @State private var connectSource = ""
    @State private var confirmBlank = false
    @State private var creatingBlank = false
    @State private var deciding = false

    /// Тот же масштабируемый размер, что рисует полотно: проверка свободного
    /// места при вставке не должна расходиться с отрисовкой.
    @ScaledMetric(relativeTo: .body) private var nodeWidth: CGFloat = TFGraph.nodeWidth
    @ScaledMetric(relativeTo: .body) private var nodeHeight: CGFloat = TFGraph.editorSize.height

    private struct NodeSheetID: Identifiable { let id: String }

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }
    private var runActive: Bool { model.factory.runActive }
    private var editable: Bool { isOwner && !runActive && model.factory.template != nil }
    private var waitingOwnerBanner: Bool {
        isOwner && model.factory.detail?.run.status == "waiting_owner"
    }
    private var anchorKey: String {
        nodes.contains(where: { $0.key == selectedKey }) ? selectedKey : ""
    }
    private var addPreset: CoordinationBoard.StepPreset {
        CoordinationBoard.StepPreset(after: anchorKey.isEmpty ? [] : [anchorKey], before: [])
    }
    private var pollKey: String {
        "\(taskID)-\(model.factory.detail?.run.status ?? "none")"
    }

    private var blueprintNodes: [BlueprintNode] {
        // Позиции по уровням графа, а не парами по индексу: родитель над
        // детьми, соседи одного уровня рядом и по центру. Иначе узлы
        // сбиваются в кучу, а связи идут вверх и пересекаются.
        let levels = CoordinationBoard.levels(slots: nodes.map(\.key), edges: model.canvasEdges)
        var levelOf: [String: Int] = [:]
        var columnOf: [String: Int] = [:]
        var countOf: [Int: Int] = [:]
        for (row, level) in levels.enumerated() {
            countOf[row] = level.count
            for (column, key) in level.enumerated() {
                levelOf[key] = row
                columnOf[key] = column
            }
        }
        let widest = countOf.values.max() ?? 1
        let stepX = BlueprintRules.nodeWidth + BlueprintRules.nodeGapX
        let stepY = BlueprintRules.nodeHeight + BlueprintRules.nodeGapY
        return nodes.enumerated().map { index, item in
            let row = levelOf[item.key] ?? index / 2
            let column = columnOf[item.key] ?? index % 2
            let count = countOf[row] ?? 1
            let centered = CGFloat(widest - count) / 2 * stepX
            let fallback = BlueprintRules.storedPoint(CGPoint(
                x: 10 + centered + CGFloat(column) * stepX,
                y: 170 + CGFloat(row) * stepY
            ))
            return BlueprintNode(key: item.key, title: item.title, kind: item.kind ?? .worker,
                                 config: model.nodeDef(for: item.key)?.config ?? [:],
                                 position: movedPositions[item.key] ?? fallback,
                                 status: item.status)
        }
    }

    private var blueprintEdges: [BlueprintEdge] {
        model.canvasEdgeDefs.map {
            BlueprintEdge(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
        }
    }

    var body: some View {
        ZStack {
            Color.tfCardDeep.ignoresSafeArea()
            if !nodes.isEmpty {
                WorkflowBlueprintCanvas(
                    nodes: blueprintNodes,
                    edges: blueprintEdges,
                    selectedKey: selectedKey,
                    editable: editable,
                    focusRequest: nil,
                    onSelect: { key in
                        if key.isEmpty {
                            selectedKey = ""
                            nodeSheetID = nil
                        } else {
                            selectedKey = key
                            nodeSheetID = NodeSheetID(id: key)
                        }
                    },
                    onMoveNode: { key, position in
                        movedPositions[key] = position
                    },
                    onConnect: { from, to in
                        Task { _ = await connect(from: from, to: to, when: WorkflowEdgeWhen.defaultRaw) }
                    },
                    onInspect: { key in
                        selectedKey = key
                        nodeSheetID = NodeSheetID(id: key)
                    },
                    onRemoveNode: { key in
                        Task {
                            let failure = await model.removeNode(key: key)
                            if failure == nil {
                                movedPositions[key] = nil
                                if selectedKey == key { selectedKey = "" }
                            }
                        }
                    },
                    onRequestConnect: { key in
                        connectSource = key
                        showEdges = true
                    },
                    toolsBottomPadding: waitingOwnerBanner ? 152 : 104,
                    runActive: runActive,
                    canStartRun: isOwner && !runActive && model.factory.template != nil,
                    onStartRun: isOwner ? { startRun() } : nil,
                    onStopRun: isOwner ? { stopRun() } : nil
                )
                .ignoresSafeArea()
            } else if model.loaded {
                emptyState
            } else {
                TFLoading(.inline)
            }

            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                footer
            }
        }
        .task { await model.load(taskID: taskID, trigger: "full-\(taskID)") }
        .task(id: pollKey) {
            while !Task.isCancelled {
                guard let status = model.factory.detail?.run.status,
                      status == "queued" || status == "running" else { return }
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                await model.factory.refresh(taskID: taskID)
            }
        }
        .tfSheet(item: $nodeSheetID) { ref in
            nodeSheet(key: ref.id)
        }
        .tfSheet(isPresented: $showAddNode) {
            addNodeSheet
        }
        .tfSheet(isPresented: $showImport) {
            FactoryImportSheet { text in
                await model.factory.importSchema(text, taskID: taskID)
            }
        }
        .tfSheet(isPresented: $showEdges) {
            edgesSheet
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
        .confirmationDialog("Создать пустой граф?", isPresented: $confirmBlank, titleVisibility: .visible) {
            Button("Создать") { Task { await createBlank() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Будет создан и выбран новый шаблон с одним узлом «Триггер».")
        }
        .onChange(of: model.factory.chosenTemplate) { _, _ in
            movedPositions = [:]
            selectedKey = ""
            nodeSheetID = nil
        }
        .accessibilityIdentifier("task.graph.fullscreen")
        .hintAnchor(HintAnchorID.planWindowScreen)
    }

    private var emptyState: some View {
        VStack(spacing: TFSpacing.md) {
            TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                         text: "Рабочего процесса ещё нет",
                         description: "Выберите шаблон в шапке, импортируйте схему или начните с пустого графа.")
            if isOwner {
                WorkflowChromeGroup {
                    VStack(spacing: 0) {
                        WorkflowChromeSegment(title: "Начать с пустого графа",
                                              identifier: "task.graph.blank",
                                              enabled: !creatingBlank) {
                            Task { await createBlank() }
                        }
                        WorkflowChromeDivider(axis: .vertical)
                        WorkflowChromeSegment(title: "Импорт JSON-схемы",
                                              identifier: "task.graph.import.empty") {
                            showImport = true
                        }
                    }
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .tfTypeFont(size: 15, weight: .semibold)
                        .foregroundStyle(Color.tfText)
                        .frame(width: 44, height: 44)
                        .background(Color.tfCard.opacity(0.92), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Свернуть в превью")
                .accessibilityIdentifier("task.graph.collapse")
                Spacer(minLength: 0)
                Text("РАБОЧИЙ ПРОЦЕСС")
                    .tfText(.title)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button("React Flow") { showReactFlow = true }
                    .tfText(.caption)
                    .foregroundStyle(Color.tfText)
                    .accessibilityIdentifier("task.graph.reactflow")
            }
            .padding(.horizontal, 16)
            HStack(spacing: 8) {
                if isOwner, !model.factory.publishedTemplates.isEmpty {
                    WorkflowTemplatePicker(
                        name: model.factory.displayedTemplateName,
                        templates: model.factory.publishedTemplates,
                        enabled: !runActive,
                        identifier: "task.graph.template",
                        onImport: { showImport = true },
                        onBlank: {
                            if nodes.isEmpty { Task { await createBlank() } } else { confirmBlank = true }
                        },
                        exportText: model.factory.exportTemplateText,
                        exportName: model.factory.displayedTemplateName
                    ) { slug in
                        Task { await model.factory.chooseTemplate(slug) }
                    }
                } else {
                    Text(model.factory.displayedTemplateName)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                }
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    Circle().fill(statusTint).frame(width: 6, height: 6)
                    Text(runSummary)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 18)
            if editable {
                HStack {
                    Button { showAddNode = true } label: {
                        Label("Создать узел", systemImage: "plus")
                            .tfText(.body)
                            .frame(minHeight: 44)
                    }
                    .foregroundStyle(Color.tfText)
                    .accessibilityIdentifier("task.graph.add-node")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
            } else if isOwner, runActive {
                Text("Узлы можно менять после завершения запуска.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, 18)
            }
            if let message = model.factory.error {
                errorLine(message)
                    .padding(.horizontal, 18)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0.92), Color.black.opacity(0.62), Color.clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 280)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
    }

    private var runSummary: String {
        let done = nodes.filter(\.isDone).count
        let state: String
        if let status = model.factory.detail?.run.status {
            state = factoryRunStatusTitle(status)
        } else {
            state = "Ожидает запуска"
        }
        return "\(done) из \(nodes.count) · \(state)"
    }

    private var statusTint: Color {
        guard let status = model.factory.detail?.run.status else { return Color.tfSub }
        return WorkflowStatusStyle(status).tint
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if isOwner, let run = model.factory.detail?.run, run.status == "waiting_owner" {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.tfOrange).frame(width: 6, height: 6)
                        Text("Ждёт вашего решения")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfOrange)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    WorkflowChromeGroup {
                        HStack(spacing: 0) {
                            WorkflowChromeSegment(title: "Отклонить",
                                                  identifier: "task.graph.reject",
                                                  enabled: !deciding) {
                                Task { await decide(run, approve: false) }
                            }
                            WorkflowChromeDivider(axis: .horizontal)
                            WorkflowChromeSegment(title: "Одобрить",
                                                  identifier: "task.graph.approve",
                                                  enabled: !deciding, prominent: true,
                                                  tint: Color.tfGreen) {
                                Task { await decide(run, approve: true) }
                            }
                        }
                    }
                }
            }
            // Запуск и остановка живут ровно в одном месте — в сгруппированном
            // хроме на полотне. Отдельных пилюль «Запустить»/«Стоп» нет.
            HStack(spacing: 10) {
                Text("\(WorkflowStatusStyle.nodesText(nodes.count)) · \(WorkflowStatusStyle.edgesText(model.canvasEdges.count)) · \(nodes.count) из \(BlueprintRules.maxNodes)")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel("В графе \(WorkflowStatusStyle.nodesText(nodes.count)) и \(WorkflowStatusStyle.edgesText(model.canvasEdges.count)), лимит \(BlueprintRules.maxNodes)")
                Spacer(minLength: 6)
                if !selectedKey.isEmpty {
                    WorkflowChromeGroup {
                        WorkflowChromeSegment(title: "Настройки узла", symbol: "info.circle",
                                              identifier: "task.graph.inspector.open") {
                            nodeSheetID = NodeSheetID(id: selectedKey)
                        }
                    }
                    .fixedSize()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(alignment: .bottom) {
            LinearGradient(colors: [Color.clear, Color.black.opacity(0.86)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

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

    private func errorLine(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .tfTypeFont(size: 11, weight: .semibold)
                .foregroundStyle(Color.tfOrange)
            Text(message)
                .tfText(.caption)
                .foregroundStyle(Color.tfText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.tfCard2.opacity(0.96),
                    in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
                .strokeBorder(Color.tfOrange.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("task.graph.error")
    }

    @discardableResult
    private func connect(from: String, to: String, when: String) async -> String? {
        guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
        if let problem = BlueprintRules.connectProblem(from: from, to: to, nodes: blueprintNodes, edges: blueprintEdges) {
            return problem
        }
        return await model.factory.applyOps(
            [FactoryEdgeOps.add(from: from, to: to, when: when)], taskID: taskID
        )
    }

    private func freeSlot(excluding existing: [BlueprintNode]) -> CGPoint {
        // Место ищем в том же вертикальном виде, в каком граф читается:
        // две колонки соседей, ряды вниз. Наружу отдаём координаты хранения.
        let columns: [CGFloat] = [10, 10 + nodeWidth + BlueprintRules.nodeGapX]
        var y: CGFloat = 170
        while y < 6000 {
            for x in columns {
                let point = CGPoint(x: x, y: y)
                let overlaps = existing.contains { node in
                    let shown = BlueprintRules.displayPoint(node.position)
                    return abs(shown.x - point.x) < nodeWidth + 8
                        && abs(shown.y - point.y) < nodeHeight + 8
                }
                if !overlaps { return BlueprintRules.storedPoint(point) }
            }
            y += nodeHeight + BlueprintRules.nodeGapY
        }
        return BlueprintRules.storedPoint(CGPoint(x: 10, y: y))
    }

    private func addNode(key: String, title: String, kind: FactoryNodeKind,
                         config: [String: JSONValue]) async -> String? {
        guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
        if blueprintNodes.count >= BlueprintRules.maxNodes {
            return "Полотно поддерживает до \(BlueprintRules.maxNodes) узлов. Удалите узел, чтобы добавить новый."
        }
        let position = freeSlot(excluding: blueprintNodes)
        movedPositions[key] = position
        let failure = await model.addNode(
            key: key, title: title, kind: kind, config: config,
            after: anchorKey.isEmpty ? nil : anchorKey
        )
        if let failure {
            movedPositions[key] = nil
            return failure
        }
        selectedKey = key
        return nil
    }

    private func removeEdge(_ edge: WorkflowEdgeItem) async -> String? {
        guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
        return await model.factory.applyOps(
            [FactoryEdgeOps.remove(from: edge.from, to: edge.to)], taskID: taskID
        )
    }

    /// Смена условия связи: серверного «update_edge» нет, поэтому пара
    /// «удалить → добавить с новым условием».
    private func updateWhen(_ edge: WorkflowEdgeItem, when: String) async -> String? {
        guard editable else { return "Правка недоступна во время запуска или без прав владельца" }
        return await model.factory.applyOps([
            FactoryEdgeOps.remove(from: edge.from, to: edge.to),
            FactoryEdgeOps.add(from: edge.from, to: edge.to, when: when),
        ], taskID: taskID)
    }

    private func createBlank() async {
        creatingBlank = true
        defer { creatingBlank = false }
        _ = await model.factory.createBlankGraph(taskID: taskID)
    }

    private func decide(_ run: ApiFactoryRun, approve: Bool) async {
        deciding = true
        defer { deciding = false }
        await model.factory.decide(run, approve: approve, taskID: taskID)
    }

    @ViewBuilder
    private func nodeSheet(key: String) -> some View {
        if let def = model.nodeDef(for: key) {
            let info = model.runInfo(for: key)
            FactoryNodeSheet(
                nodeKey: key, title: def.title, kind: def.kind, config: def.config,
                status: info.status, statusLabel: info.label, statusError: info.error, output: info.output,
                artifacts: info.artifacts, editable: editable,
                onSave: { title, kind, config in
                    await model.updateNode(key: key, title: title, kind: kind, config: config)
                },
                onRemove: {
                    let failure = await model.removeNode(key: key)
                    if failure == nil {
                        movedPositions[key] = nil
                        if selectedKey == key { selectedKey = "" }
                    }
                    return failure
                }
            )
        } else {
            Text("Узел не найден").tfText(.meta).foregroundStyle(Color.tfSub)
        }
    }

    private var addNodeSheet: some View {
        let preset = addPreset
        let titles = Dictionary(model.canvasNodes.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
        return FactoryAddNodeSheet(
            preset: preset,
            existingKeys: Set(model.canvasNodes.map(\.key)),
            afterTitles: preset.after.map { titles[$0] ?? $0 },
            beforeTitles: preset.before.map { titles[$0] ?? $0 },
            onSave: { key, title, kind, config in
                await addNode(key: key, title: title, kind: kind, config: config)
            }
        )
    }

    private var edgesSheet: some View {
        WorkflowEdgesSheet(
            nodes: nodes.map { (key: $0.key, title: $0.title) },
            edges: blueprintEdges.map {
                WorkflowEdgeItem(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
            },
            editable: editable,
            initialSource: connectSource,
            onConnect: { from, to, when in await connect(from: from, to: to, when: when) },
            onRemove: { edge in await removeEdge(edge) },
            onUpdateWhen: { edge, when in await updateWhen(edge, when: when) },
            onClose: {
                showEdges = false
                connectSource = ""
            }
        )
    }
}
