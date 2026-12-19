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

// MARK: - Мини-граф превью в карточке

struct TaskPreviewMiniGraph: View {
    let nodes: [TaskPreviewNode]
    let edges: [TaskPreviewEdge]

    private struct Placed {
        let node: TaskPreviewNode
        let rect: CGRect
        let index: Int
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let placed = layout(nodes: Array(nodes.prefix(6)), size: size)
            let byKey = Dictionary(uniqueKeysWithValues: placed.map { ($0.node.id, $0) })
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for edge in edges {
                        guard let a = byKey[edge.from]?.rect, let b = byKey[edge.to]?.rect else { continue }
                        let start = CGPoint(x: a.midX, y: a.midY)
                        let end = CGPoint(x: b.midX, y: b.midY)
                        var path = Path()
                        let bend = max(20, abs(end.x - start.x) * 0.5)
                        let sign: CGFloat = end.x >= start.x ? 1 : -1
                        path.move(to: start)
                        path.addCurve(to: end,
                                      control1: CGPoint(x: start.x + bend * sign, y: start.y),
                                      control2: CGPoint(x: end.x - bend * sign, y: end.y))
                        context.stroke(path, with: .color(Color.white.opacity(0.08)),
                                       style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        let gradient = Gradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.24)])
                        context.stroke(path,
                                       with: .linearGradient(gradient, startPoint: start, endPoint: end),
                                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }
                }
                .frame(width: size.width, height: size.height)
                ForEach(placed, id: \.node.id) { item in
                    nodePill(item)
                        .frame(width: item.rect.width, height: item.rect.height)
                        .position(x: item.rect.midX, y: item.rect.midY)
                }
            }
        }
        .background(Color.tfCardDeep, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityHidden(true)
    }

    private func shortTitle(_ title: String) -> String {
        let words = title.split(separator: " ")
        if words.count > 1, let first = words.first, first.count >= 4 { return String(first) }
        return title
    }

    private func nodePill(_ item: Placed) -> some View {
        HStack(spacing: 3) {
            Image(systemName: item.node.kind.symbol)
                .tfTypeFont(size: 9, weight: .semibold)
                .foregroundStyle(Color.tfSub)
            Text(shortTitle(item.node.title))
                .tfText(.caption)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(item.index == 0 ? Color.white.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 1)
        }
    }

    private func layout(nodes: [TaskPreviewNode], size: CGSize) -> [Placed] {
        guard !nodes.isEmpty, size.width > 10 else { return [] }
        let gap: CGFloat = 5
        let pad: CGFloat = 5
        let topCount = min(nodes.count, 4)
        let bottom = Array(nodes.dropFirst(topCount).prefix(2))
        let pillHeight: CGFloat = 32
        let topY: CGFloat = 14
        let bottomY: CGFloat = min(size.height - pillHeight - 8, topY + pillHeight + 20)
        let widthForRow: (Int) -> CGFloat = { count in
            guard count > 0 else { return 0 }
            return (size.width - pad * 2 - gap * CGFloat(count - 1)) / CGFloat(count)
        }
        let topWidth = widthForRow(topCount)
        var result: [Placed] = []
        for (index, node) in nodes.prefix(topCount).enumerated() {
            let x = pad + CGFloat(index) * (topWidth + gap)
            result.append(Placed(node: node, rect: CGRect(x: x, y: topY, width: topWidth, height: pillHeight), index: index))
        }
        if !bottom.isEmpty {
            let total = topWidth * CGFloat(bottom.count) + gap * CGFloat(bottom.count - 1)
            let startX = (size.width - total) / 2
            for (offset, node) in bottom.enumerated() {
                let x = startX + CGFloat(offset) * (topWidth + gap)
                result.append(Placed(node: node, rect: CGRect(x: x, y: bottomY, width: topWidth, height: pillHeight), index: topCount + offset))
            }
        }
        return result
    }
}

// MARK: - Нативная шторка описания задачи

struct TaskDescriptionSheet: View {
    let task: ApiTask
    let onSaved: (ApiTask) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var notes: String
    @State private var due: Date
    @State private var saving = false
    @State private var error: String?

    private let api = APIClient()

    init(task: ApiTask, onSaved: @escaping (ApiTask) -> Void) {
        self.task = task
        self.onSaved = onSaved
        _title = State(initialValue: task.title)
        _notes = State(initialValue: task.description ?? "")
        _due = State(initialValue: TaskPreviewFormat.dueDate(for: task))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Название") {
                    TextField("Название задачи", text: $title, axis: .vertical)
                        .lineLimit(1...3)
                        .accessibilityIdentifier("task.description.title")
                }
                Section("Описание") {
                    TextField("Описание задачи", text: $notes, axis: .vertical)
                        .lineLimit(4...10)
                        .accessibilityIdentifier("task.description.notes")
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
        let fields: [String: JSONValue] = [
            "title": .string(trimmedTitle),
            "description": trimmedNotes.isEmpty ? .null : .string(trimmedNotes),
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
    @State private var showEdges = false
    @State private var confirmBlank = false
    @State private var creatingBlank = false
    @State private var deciding = false
    @State private var edgeError: String?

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
        nodes.enumerated().map { index, item in
            let column = index % 2
            let row = index / 2
            let fallback = CGPoint(x: column == 0 ? 10 : 214, y: 170 + CGFloat(row) * 180)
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
                        connect(from: from, to: to)
                    },
                    toolsBottomPadding: waitingOwnerBanner ? 152 : 104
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
            edgeError = nil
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
                VStack(spacing: TFSpacing.sm) {
                    footerPill("Начать с пустого графа", identifier: "task.graph.blank", enabled: !creatingBlank) {
                        Task { await createBlank() }
                    }
                    footerPill("Импорт JSON-схемы", identifier: "task.graph.import.empty") {
                        showImport = true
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
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)
            HStack(spacing: 8) {
                if isOwner, !model.factory.publishedTemplates.isEmpty {
                    Menu {
                        ForEach(model.factory.publishedTemplates) { template in
                            Button("\(template.name) · v\(template.version)") {
                                Task { await model.factory.chooseTemplate(template.slug) }
                            }
                        }
                    } label: {
                        Text("\(model.factory.currentTemplateName) ⌄")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfText)
                            .lineLimit(1)
                    }
                    .accessibilityIdentifier("task.graph.template")
                } else {
                    Text(model.factory.currentTemplateName)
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
            if isOwner {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        headerPill("+ Узел", identifier: "task.graph.add",
                                   enabled: editable && nodes.count < BlueprintRules.maxNodes) {
                            showAddNode = true
                        }
                        headerPill("Импорт", identifier: "task.graph.import", enabled: !creatingBlank) {
                            showImport = true
                        }
                        headerPill("Пустой граф", identifier: "task.graph.blank", enabled: !creatingBlank) {
                            if nodes.isEmpty {
                                Task { await createBlank() }
                            } else {
                                confirmBlank = true
                            }
                        }
                        headerPill("Связи (\(model.canvasEdges.count))", identifier: "task.graph.edges",
                                   enabled: !nodes.isEmpty) {
                            edgeError = nil
                            showEdges = true
                        }
                    }
                    .padding(.horizontal, 18)
                }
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
        switch status {
        case "running": return .tfBlue
        case "succeeded": return .tfGreen
        case "failed", "blocked": return .tfOrange
        default: return .tfSub
        }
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
                    footerPill("Отклонить", identifier: "task.graph.reject", enabled: !deciding) {
                        Task { await decide(run, approve: false) }
                    }
                    footerPill("Одобрить", identifier: "task.graph.approve", enabled: !deciding, prominent: true) {
                        Task { await decide(run, approve: true) }
                    }
                }
            }
            HStack(spacing: 10) {
                Text("\(nodes.count) узлов · \(model.canvasEdges.count) связей")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                Spacer(minLength: 6)
                footerPill(runActive ? "■ Отменить" : "■ Стоп",
                           identifier: "task.graph.stop",
                           enabled: runActive && isOwner) {
                    if let run = model.factory.detail?.run, runActive {
                        Task { await model.factory.cancelRun(run, taskID: taskID) }
                    }
                }
                footerPill("▶ Запустить", identifier: "task.graph.start",
                           enabled: !runActive && isOwner && model.factory.template != nil,
                           prominent: true) {
                    Task { await model.factory.start(taskID: taskID) }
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

    private func headerPill(_ title: String, identifier: String, enabled: Bool = true,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .tfText(.caption)
                .foregroundStyle(enabled ? Color.tfText : Color.tfSub)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(minHeight: 32)
                .background(Color.tfCard2, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
    }

    private func footerPill(_ title: String, identifier: String, enabled: Bool = true,
                            prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .tfText(.meta)
                .fontWeight(prominent ? .semibold : .regular)
                .foregroundStyle(enabled ? Color.tfText : Color.tfSub)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .background(Color.tfCard2, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white.opacity(prominent ? 0.18 : 0.10), lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityIdentifier(identifier)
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

    private func nodeTitle(_ key: String) -> String {
        model.canvasNodes.first(where: { $0.key == key })?.title ?? key
    }

    private func connect(from: String, to: String) {
        guard editable,
              BlueprintRules.canConnect(from: from, to: to, nodes: blueprintNodes, edges: blueprintEdges) else { return }
        let ops: [JSONValue] = [.object([
            "op": .string("add_edge"),
            "edge": .object([
                "from": .string(from),
                "to": .string(to),
                "when": .string("on_success"),
            ]),
        ])]
        Task { _ = await model.factory.applyOps(ops, taskID: taskID) }
    }

    private func freeSlot(excluding existing: [BlueprintNode]) -> CGPoint {
        let columns: [CGFloat] = [10, 214]
        var y: CGFloat = 170
        while y < 6000 {
            for x in columns {
                let point = CGPoint(x: x, y: y)
                let overlaps = existing.contains { node in
                    abs(node.position.x - point.x) < BlueprintRules.nodeWidth + 8
                        && abs(node.position.y - point.y) < BlueprintRules.nodeHeight + 8
                }
                if !overlaps { return point }
            }
            y += 180
        }
        return CGPoint(x: 10, y: y)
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

    private func removeEdge(_ edge: BlueprintEdge) async {
        guard editable else { return }
        edgeError = nil
        let ops: [JSONValue] = [.object([
            "op": .string("remove_edge"),
            "from": .string(edge.from),
            "to": .string(edge.to),
        ])]
        if let failure = await model.factory.applyOps(ops, taskID: taskID) {
            edgeError = failure
        }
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
                statusLabel: info.label, statusError: info.error, output: info.output,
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if blueprintEdges.isEmpty {
                        Text("Связей пока нет.")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    } else {
                        ForEach(blueprintEdges) { edge in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(nodeTitle(edge.from)) → \(nodeTitle(edge.to))")
                                        .tfText(.body)
                                        .foregroundStyle(Color.tfText)
                                        .lineLimit(2)
                                    Text(edge.when == "on_success" ? "После успеха" : edge.when)
                                        .tfText(.caption)
                                        .foregroundStyle(Color.tfSub)
                                }
                                Spacer(minLength: 0)
                                if editable {
                                    Button {
                                        Task { await removeEdge(edge) }
                                    } label: {
                                        Text("Удалить")
                                            .tfText(.meta)
                                            .foregroundStyle(Color.tfText)
                                            .padding(.horizontal, 12)
                                            .frame(height: 36)
                                            .background(Color.tfCard2, in: Capsule())
                                            .overlay { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1) }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("task.graph.edge.remove.\(edge.from)-\(edge.to)")
                                }
                            }
                            .padding(TFSpacing.sm)
                            .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                            }
                        }
                    }
                    if let edgeError {
                        Text(edgeError)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfOrange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(TFSpacing.screenHorizontal)
            }
            .tfScreenBackground()
            .navigationTitle("Связи графа")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { showEdges = false }
                }
            }
        }
    }
}
