import SwiftUI

// Превью-карточка задачи для списка и канбана (утверждённый макет
// `states.html`): верх — название, описание, срок и номер (открывает шторку
// описания), низ — превью рабочего процесса с иконкой разворота (открывает
// полотно на весь экран).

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

// MARK: - Форматирование даты/срока

enum TaskPreviewFormat {
    static let months = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
    static let weekdays = ["вс", "пн", "вт", "ср", "чт", "пт", "сб"]

    static func moscowCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        return calendar
    }

    /// «18 дек, 18:00» или дата создания, если срок не задан.
    static func dueText(for task: ApiTask) -> String {
        if let raw = task.dueDate, let date = dateFromStorage(raw) {
            let calendar = moscowCalendar()
            let comps = calendar.dateComponents([.day, .month], from: date)
            let day = comps.day ?? 0
            let month = months[max(0, min(11, (comps.month ?? 1) - 1))]
            if let time = task.startTime, !time.isEmpty {
                return "\(day) \(month), \(time)"
            }
            return "\(day) \(month)"
        }
        let created = TaskPlanCardBody.createdText(task.createdAt)
        if !created.isEmpty { return created }
        return "Без срока"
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
}

// MARK: - Мини-граф превью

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
            let placed = layout(nodes: Array(nodes.prefix(6)), edges: edges, size: size)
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

    /// В превью — первое слово длинного названия («Исследование API» →
    /// «Исследование»), чтобы подписи не обрезались в узкой карточке.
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

    private func layout(nodes: [TaskPreviewNode], edges: [TaskPreviewEdge], size: CGSize) -> [Placed] {
        guard !nodes.isEmpty, size.width > 10 else { return [] }
        let compact = size.height < 90
        let gap: CGFloat = 5
        let pad: CGFloat = 5
        let topCount = min(nodes.count, compact ? 4 : 4)
        let bottom = Array(nodes.dropFirst(topCount).prefix(2))
        let pillHeight: CGFloat = compact ? 28 : 32
        let topY: CGFloat = compact ? max(4, (size.height - pillHeight) / 2) : 14
        let bottomY: CGFloat = compact ? topY : min(size.height - pillHeight - 8, topY + pillHeight + 20)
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
            let bottomWidth = topWidth
            let total = bottomWidth * CGFloat(bottom.count) + gap * CGFloat(bottom.count - 1)
            let startX = (size.width - total) / 2
            for (offset, node) in bottom.enumerated() {
                let x = startX + CGFloat(offset) * (bottomWidth + gap)
                result.append(Placed(node: node, rect: CGRect(x: x, y: bottomY, width: bottomWidth, height: pillHeight), index: topCount + offset))
            }
        }
        return result
    }
}

// MARK: - Превью-карточка задачи

struct TaskPreviewCard: View {
    let task: ApiTask
    let workflow: TaskPreviewWorkflow?
    let onOpenDescription: () -> Void
    let onOpenGraph: () -> Void

    private var descriptionText: String {
        let text = (task.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Описание не добавлено" : text
    }

    private var hasDescription: Bool {
        !(task.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpenDescription) {
                topContent
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tasks.preview.top.\(task.id)")

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            Button(action: onOpenGraph) {
                graphContent
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tasks.preview.graph.\(task.id)")
        }
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.tfTaskListCard)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                }
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, 4)
    }

    private var topContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Text(task.title)
                    .tfText(.listTitle)
                    .foregroundStyle(Color.tfText)
                    .strikethrough(task.status == .completed, color: Color.tfSub)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "pencil")
                    .tfTypeFont(size: 12, weight: .medium)
                    .foregroundStyle(Color.tfSub)
                    .frame(width: 28, height: 28)
                    .background(Color.tfCard2, in: Circle())
                    .accessibilityHidden(true)
            }
            Text(descriptionText)
                .tfText(.row)
                .foregroundStyle(hasDescription ? Color.tfSub : Color.tfDim)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.top, 6)
            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .tfTypeFont(size: 11, weight: .medium)
                    .foregroundStyle(Color.tfSub)
                Text(TaskPreviewFormat.dueText(for: task))
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(TaskNumber.text(forCreatedAt: task.createdAt) ?? "")
                    .tfText(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Color.tfDim)
                    .lineLimit(1)
            }
            .padding(.top, 11)
        }
        .padding(.horizontal, 16)
        .padding(.top, 15)
        .padding(.bottom, 13)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var graphContent: some View {
        if let workflow, !workflow.nodes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("РАБОЧИЙ ПРОЦЕСС")
                        .tfText(.caption)
                        .fontWeight(.semibold)
                        .tracking(0.8)
                        .foregroundStyle(Color.tfDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        Circle().fill(Color.tfSub).frame(width: 5, height: 5)
                        Text("\(workflow.templateName) · \(workflow.doneCount) из \(workflow.nodes.count)")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfSub)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .tfTypeFont(size: 9, weight: .semibold)
                        .foregroundStyle(Color.tfText)
                        .frame(width: 24, height: 24)
                        .background(Color.tfCard2, in: Circle())
                        .overlay { Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1) }
                        .accessibilityHidden(true)
                }
                TaskPreviewMiniGraph(nodes: workflow.nodes, edges: workflow.edges)
                    .frame(height: 112)
            }
            .padding(.horizontal, 14)
            .padding(.top, 11)
            .padding(.bottom, 13)
            .contentShape(Rectangle())
        } else {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .tfTypeFont(size: 12, weight: .semibold)
                    .foregroundStyle(Color.tfSub)
                    .frame(width: 24, height: 24)
                    .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Рабочий процесс не настроен")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfDim)
                Spacer(minLength: 6)
                Text("Начать →")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
    }
}

// MARK: - Шторка описания (half → full)

struct TaskDescriptionDay: Identifiable, Equatable {
    let id: Int
    let storage: String
    let label: String
}

struct TaskDescriptionSheet: View {
    let task: ApiTask
    let onSaved: (ApiTask) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var notes: String
    @State private var dayIndex: Int
    @State private var hour: Int
    @State private var minute: Int
    @State private var saving = false
    @State private var error: String?

    private let days: [TaskDescriptionDay]
    private let api = APIClient()

    init(task: ApiTask, onSaved: @escaping (ApiTask) -> Void) {
        self.task = task
        self.onSaved = onSaved
        let builtDays = Self.makeDays()
        _title = State(initialValue: task.title)
        _notes = State(initialValue: task.description ?? "")
        let match = task.dueDate.flatMap { due in builtDays.first(where: { $0.storage == String(due.prefix(10)) }) }
        _dayIndex = State(initialValue: match?.id ?? 0)
        let timeParts = (task.startTime ?? "18:00").split(separator: ":")
        let h = timeParts.first.flatMap { Int($0) } ?? 18
        let m = timeParts.count > 1 ? (Int(timeParts[1]) ?? 0) : 0
        _hour = State(initialValue: max(0, min(23, h)))
        _minute = State(initialValue: max(0, min(59, m)))
        days = builtDays.isEmpty ? [TaskDescriptionDay(id: 0, storage: Self.todayStorage(), label: "Сегодня")] : builtDays
    }

    private static func todayStorage() -> String {
        TaskPreviewFormat.storageString(from: Date())
    }

    private static func makeDays() -> [TaskDescriptionDay] {
        let calendar = TaskPreviewFormat.moscowCalendar()
        let start = TaskDay.startOfDay(Date(), timeZone: TaskPreviewFormat.moscowCalendar().timeZone)
        var result: [TaskDescriptionDay] = []
        for offset in 0..<14 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let comps = calendar.dateComponents([.day, .month, .weekday], from: date)
            let day = comps.day ?? 1
            let month = TaskPreviewFormat.months[max(0, min(11, (comps.month ?? 1) - 1))]
            let label: String
            if offset == 0 {
                label = "Сегодня, \(day) \(month)"
            } else if offset == 1 {
                label = "Завтра, \(day) \(month)"
            } else {
                let weekday = TaskPreviewFormat.weekdays[max(0, min(6, (comps.weekday ?? 1) - 1))]
                label = "\(weekday), \(day) \(month)"
            }
            result.append(TaskDescriptionDay(id: offset, storage: TaskPreviewFormat.storageString(from: date), label: label))
        }
        return result
    }

    private var safeDayIndex: Int {
        min(max(dayIndex, 0), max(0, days.count - 1))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center) {
                    Text("ЗАДАЧА")
                        .tfText(.title)
                        .foregroundStyle(Color.tfText)
                    Spacer(minLength: 0)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .tfTypeFont(size: 12, weight: .semibold)
                            .foregroundStyle(Color.tfSub)
                            .frame(width: 30, height: 30)
                            .background(Color.tfCard2, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Закрыть")
                }

                HStack(spacing: 8) {
                    Text(TaskNumber.text(forCreatedAt: task.createdAt) ?? "")
                        .tfText(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Color.tfDim)
                        .padding(.horizontal, 10)
                        .frame(height: 25)
                        .background(Color.tfCard2, in: Capsule())
                    Spacer(minLength: 0)
                }

                field("НАЗВАНИЕ") {
                    TextField("Название задачи", text: $title, axis: .vertical)
                        .tfText(.title)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1...3)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                        }
                        .accessibilityIdentifier("task.description.title")
                }

                field("ОПИСАНИЕ") {
                    TextField("Описание задачи", text: $notes, axis: .vertical)
                        .tfText(.body)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(3...8)
                        .frame(minHeight: 86, alignment: .topLeading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 10)
                        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                        }
                        .accessibilityIdentifier("task.description.notes")
                }

                field("СРОК") {
                    HStack(spacing: 0) {
                        Picker("Дата", selection: $dayIndex) {
                            ForEach(days) { day in
                                Text(day.label).tag(day.id)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .accessibilityIdentifier("task.description.day")
                        Picker("Часы", selection: $hour) {
                            ForEach(0..<24, id: \.self) { value in
                                Text(String(format: "%02d", value)).tag(value)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(width: 64)
                        .clipped()
                        .accessibilityIdentifier("task.description.hour")
                        Picker("Минуты", selection: $minute) {
                            ForEach(0..<60, id: \.self) { value in
                                Text(String(format: "%02d", value)).tag(value)
                            }
                        }
                        .pickerStyle(.wheel)
                        .frame(width: 64)
                        .clipped()
                        .accessibilityIdentifier("task.description.minute")
                    }
                    .frame(height: 150)
                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
                    }
                    .clipped()
                }

                if let error { TFErrorBanner(error, variant: .block) }

                Button { Task { await save() } } label: {
                    Text(saving ? "Сохранение…" : "Сохранить")
                        .tfText(.body)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.tfText)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(saving ? 0.6 : 1)
                .accessibilityIdentifier("task.description.save")
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .background(Color.tfCard, in: Rectangle())
        .accessibilityIdentifier("task.description.sheet")
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .tfText(.caption)
                .fontWeight(.semibold)
                .tracking(1.2)
                .foregroundStyle(Color.tfDim)
            content()
        }
    }

    private func save() async {
        saving = true
        error = nil
        defer { saving = false }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }
        let day = days[safeDayIndex]
        let time = String(format: "%02d:%02d", hour, minute)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let fields: [String: JSONValue] = [
            "title": .string(trimmedTitle),
            "description": trimmedNotes.isEmpty ? .null : .string(trimmedNotes),
            "due_date": .string(day.storage),
            "start_time": .string(time),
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

    private struct NodeSheetID: Identifiable { let id: String }

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }
    private var runActive: Bool { model.factory.runActive }
    private var editable: Bool { isOwner && !runActive && model.factory.template != nil }

    private var blueprintNodes: [BlueprintNode] {
        nodes.enumerated().map { index, item in
            let column = index % 2
            let row = index / 2
            let position = CGPoint(x: column == 0 ? 10 : 214, y: 170 + CGFloat(row) * 180)
            return BlueprintNode(key: item.key, title: item.title, kind: item.kind ?? .worker,
                                 config: model.nodeDef(for: item.key)?.config ?? [:],
                                 position: position, status: item.status)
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
                    editable: false,
                    focusRequest: nil,
                    onSelect: { key in
                        selectedKey = key
                        nodeSheetID = NodeSheetID(id: key)
                    },
                    onMoveNode: { _, _ in },
                    onConnect: { _, _ in },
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
