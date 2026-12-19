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

    private struct NodeSheetID: Identifiable { let id: String }

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }
    private var runActive: Bool { model.factory.runActive }
    private var editable: Bool { isOwner && !runActive && model.factory.template != nil }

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
                        selectedKey = key
                        nodeSheetID = NodeSheetID(id: key)
                    },
                    onMoveNode: { key, position in
                        movedPositions[key] = position
                    },
                    onConnect: { from, to in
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
                    },
                    toolsBottomPadding: 86
                )
                .ignoresSafeArea()
            } else if model.loaded {
                TFEmptyState(icon: "point.3.connected.trianglepath.dotted",
                             text: "Рабочего процесса ещё нет",
                             description: "Выберите шаблон или импортируйте схему.")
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
        .tfSheet(item: $nodeSheetID) { ref in
            nodeSheet(key: ref.id)
        }
        .accessibilityIdentifier("task.graph.fullscreen")
        .hintAnchor(HintAnchorID.planWindowScreen)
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
            .padding(.bottom, 6)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .background(alignment: .top) {
            LinearGradient(colors: [Color.black.opacity(0.92), Color.black.opacity(0.62), Color.clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 190)
                .ignoresSafeArea(edges: .top)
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
        HStack(spacing: 10) {
            Text("\(nodes.count) узлов · \(model.canvasEdges.count) связей")
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
                .lineLimit(1)
            Spacer(minLength: 6)
            Button {
                if let run = model.factory.detail?.run, runActive {
                    Task { await model.factory.cancelRun(run, taskID: taskID) }
                }
            } label: {
                Text("■ Стоп")
                    .tfText(.meta)
                    .foregroundStyle(runActive ? Color.tfText : Color.tfSub)
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(Color.tfCard2, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(!runActive || !isOwner)
            .opacity(runActive && isOwner ? 1 : 0.5)
            .accessibilityIdentifier("task.graph.stop")
            Button {
                Task { await model.factory.start(taskID: taskID) }
            } label: {
                Text("▶ Запустить")
                    .tfText(.meta)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tfText)
                    .padding(.horizontal, 16)
                    .frame(height: 40)
                    .background(Color.tfCard2, in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(runActive || !isOwner || model.factory.template == nil)
            .opacity(runActive || model.factory.template == nil ? 0.5 : 1)
            .accessibilityIdentifier("task.graph.start")
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(alignment: .bottom) {
            LinearGradient(colors: [Color.clear, Color.black.opacity(0.86)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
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
                    await model.removeNode(key: key)
                }
            )
        } else {
            Text("Узел не найден").tfText(.meta).foregroundStyle(Color.tfSub)
        }
    }
}
