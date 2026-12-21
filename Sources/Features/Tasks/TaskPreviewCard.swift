import SwiftUI
import WebKit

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

@MainActor
private final class N8NEditorController {
    weak var webView: WKWebView?

    func click(_ selector: String, onUnavailable: @escaping () -> Void) {
        guard let webView else { onUnavailable(); return }
        let script = """
        (() => {
          if (location.origin !== 'https://maksim-ms-7d27.tail2c7bba.ts.net:8454') return false;
          const selector = '\(selector)';
          const element = document.querySelector(selector) ||
            (selector === '[data-test-id="instance-ai-canvas-action-button"]' ? document.querySelector('#instance-ai') : null);
          if (!element || element.disabled) return false;
          if (element.target === '_blank' && element.href) return element.href;
          element.click();
          return true;
        })()
        """
        webView.evaluateJavaScript(script) { result, error in
            if let address = result as? String, let url = URL(string: address), url.scheme == "https" {
                UIApplication.shared.open(url)
            } else if error != nil || (result as? Bool) != true {
                onUnavailable()
            }
        }
    }
}

private struct N8NEditorView: UIViewRepresentable {
    let controller: N8NEditorController

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let content = WKUserContentController()
        let script = """
        if (location.origin === 'https://maksim-ms-7d27.tail2c7bba.ts.net:8454') {
          const style = document.createElement('style');
          style.textContent = `
            .app-grid:has([data-test-id="canvas"]) > #sidebar,
            .app-grid:has([data-test-id="instance-ai-container"]) > #sidebar { display: none !important; }
            .app-grid:has([data-test-id="canvas"]) #header [data-test-id="folder-breadcrumbs"],
            .app-grid:has([data-test-id="canvas"]) #header [data-test-id="radio-button-executions"],
            .app-grid:has([data-test-id="canvas"]) #header [data-test-id="radio-button-evaluation"],
            .app-grid:has([data-test-id="canvas"]) [data-test-id="node-creator-plus-button"],
            .app-grid:has([data-test-id="canvas"]) [data-test-id="instance-ai-canvas-action-button"],
            .app-grid:has([data-test-id="canvas"]) [data-test-id="command-bar-button"],
            .app-grid:has([data-test-id="canvas"]) [data-test-id="add-sticky-button"],
            .app-grid:has([data-test-id="canvas"]) [data-test-id="toggle-focus-panel-button"] { display: none !important; }
            [data-test-id="instance-ai-container"] [data-test-id="chat-input-composer"] [contenteditable="true"] {
              --chat-input-editor--min-rows: 1 !important;
            }
          `;
          document.head.appendChild(style);
        }
        """
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = content
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.uiDelegate = context.coordinator
        controller.webView = webView
        if let url = URL(string: "https://maksim-ms-7d27.tail2c7bba.ts.net:8454/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKUIDelegate {
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
                UIApplication.shared.open(url)
            }
            return nil
        }
    }
}

struct TaskWorkflowFullScreen: View {
    let graphSlug: String
    var graphVersion: Int? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @State private var model = PlanWindowModel()
    @State private var selectedKey = ""
    @State private var nodeSheetID: NodeSheetID?
    @State private var movedPositions: [String: CGPoint] = [:]
    @State private var showAddNode = false
    @State private var showGraphInfo = false
    @State private var showImport = false
    @State private var showTemplates = false
    @State private var headerHeight: CGFloat = 0
    @State private var canvasPickerHeight: CGFloat = 0
    @State private var showingN8N = false
    @State private var openedN8N = false
    @State private var n8nEditor = N8NEditorController()
    @State private var n8nActionUnavailable = false

    /// Тот же масштабируемый размер, что рисует полотно: проверка свободного
    /// места при вставке не должна расходиться с отрисовкой.
    @ScaledMetric(relativeTo: .body) private var nodeWidth: CGFloat = TFGraph.nodeWidth
    @ScaledMetric(relativeTo: .body) private var nodeHeight: CGFloat = TFGraph.editorSize.height

    private struct NodeSheetID: Identifiable { let id: String }

    private var isOwner: Bool { session.currentUser?.role == .owner }
    private var nodes: [WorkflowCanvasNode] { model.canvasNodes }
    private var runActive: Bool { model.factory.runActive }
    private var editable: Bool { isOwner && !runActive && !model.factory.standaloneRunCommandPending && model.factory.template != nil }
    private var anchorKey: String {
        nodes.contains(where: { $0.key == selectedKey }) ? selectedKey : ""
    }
    private var addPreset: CoordinationBoard.StepPreset {
        CoordinationBoard.StepPreset(after: anchorKey.isEmpty ? [] : [anchorKey], before: [])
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
        NavigationStack {
            ZStack(alignment: .top) {
                canvasBody
                    .opacity(showingN8N ? 0 : 1)
                    .allowsHitTesting(!showingN8N)
                    .accessibilityHidden(showingN8N)
                if openedN8N {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: canvasPickerHeight)
                        N8NEditorView(controller: n8nEditor)
                    }
                    .opacity(showingN8N ? 1 : 0)
                    .allowsHitTesting(showingN8N)
                    .accessibilityHidden(!showingN8N)
                }
                Picker("Полотно", selection: $showingN8N) {
                    Text("Фабрика").tag(false)
                    Text("n8n").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.xs)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { canvasPickerHeight = $0 }
            }
            .background {
                if showingN8N {
                    Color(uiColor: UIColor(white: 23.0 / 255.0, alpha: 1)).ignoresSafeArea()
                }
            }
            .onChange(of: showingN8N) { _, selected in
                if selected { openedN8N = true }
            }
            .tfNativeHeader(model.factory.template?.name ?? "Граф")
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть граф", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("task.graph.collapse")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if showingN8N {
                        Menu {
                            Button("Помощник") { n8nClick("[data-test-id=\"instance-ai-canvas-action-button\"]") }
                            Button("Добавить узел") { n8nClick("[data-test-id=\"node-creator-plus-button\"]") }
                            Button("Добавить заметку") { n8nClick("[data-test-id=\"add-sticky-button\"]") }
                            Button("Палитра команд") { n8nClick("[data-test-id=\"command-bar-button\"]") }
                            Button("Панель фокуса") { n8nClick("[data-test-id=\"toggle-focus-panel-button\"]") }
                            Divider()
                            Button("Все процессы") { n8nClick("#home") }
                            Button("Шаблоны") { n8nClick("#templates") }
                            Button("Запуски") { n8nClick("[data-test-id=\"radio-button-executions\"]") }
                            Button("Проверки") { n8nClick("[data-test-id=\"radio-button-evaluation\"]") }
                            Button("Настройки n8n") { n8nClick("#settings") }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .accessibilityLabel("Действия n8n")
                    } else {
                        graphActions
                    }
                }
            }
            .alert("Действие недоступно", isPresented: $n8nActionUnavailable) {
                Button("Понятно", role: .cancel) {}
            } message: {
                Text("Откройте граф n8n и повторите попытку.")
            }
        }
    }

    private func n8nClick(_ selector: String) {
        n8nEditor.click(selector) { n8nActionUnavailable = true }
    }

    private var canvasBody: some View {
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
                    onDuplicateNodes: { keys in await duplicateNodes(keys) },
                    toolsBottomPadding: max(0, 12 - TFGraph.gridStep),
                    contentTopInset: headerHeight,
                    toolsScale: 1.5,
                    extendsGridUnderHeader: true,
                    runActive: runActive,
                    canStartRun: isOwner && model.factory.standaloneRunAvailable
                        && model.factory.template?.status == "published"
                        && !model.factory.standaloneRunCommandPending,
                    onStartRun: isOwner && model.factory.standaloneRunAvailable ? {
                        Task { await model.factory.startStandaloneRun() }
                    } : nil,
                    onStopRun: isOwner && model.factory.standaloneRunAvailable ? {
                        Task { await model.factory.stopStandaloneRun() }
                    } : nil
                )
            } else if model.loaded {
                emptyState
            } else {
                TFLoading(.inline)
            }

            // Начинаем переход над системной шапкой, а не новым слоем
            // под её нижней кромкой: сетка и затемнение не имеют шва.
            GeometryReader { proxy in
                let top = max(0, proxy.frame(in: .global).minY)
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.66), location: 0),
                    .init(color: .black.opacity(0.42), location: 0.39),
                    .init(color: .black.opacity(0.15), location: 0.71),
                    .init(color: .clear, location: 1),
                ], startPoint: .top, endPoint: .bottom)
                    .frame(height: top + headerHeight + 54)
                    .offset(y: -top)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                header
                    .padding(.top, canvasPickerHeight)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                Spacer(minLength: 0)
                footer
            }
        }
        .task { await model.openGraph(slug: graphSlug, version: graphVersion) }
        .task(id: model.factory.template.map { "\($0.slug):\($0.status)" }) {
            guard let slug = model.factory.template?.slug else { return }
            await model.factory.refreshStandaloneRun(slug: slug, reset: true)
        }
        .task(id: model.factory.detail?.run.id) {
            guard let id = model.factory.detail?.run.id else { return }
            while !Task.isCancelled, model.factory.detail?.run.id == id, runActive {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let slug = model.factory.template?.slug else { return }
                await model.factory.refreshStandaloneRun(slug: slug)
            }
        }
        .tfSheet(isPresented: $showGraphInfo) {
            if let graph = model.factory.template {
                FactoryGraphInfoSheet(title: "Настройки графа", name: graph.name,
                                      description: graph.description ?? "") { name, description in
                    await model.factory.updateGraphInfo(name: name, description: description)
                }
            }
        }
        .tfSheet(item: $nodeSheetID) { ref in
            nodeSheet(key: ref.id)
        }
        .tfSheet(isPresented: $showAddNode) {
            addNodeSheet
        }
        .tfSheet(isPresented: $showImport) {
            FactoryImportSheet { text in await model.factory.importDraft(text) }
        }
        .tfSheet(isPresented: $showTemplates) {
            FactoryTemplateCatalog(templates: model.factory.trainingTemplates, selectedSlug: nil) { slug in
                await model.factory.copyTrainingTemplate(slug)
            }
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
                         text: "Граф недоступен",
                         description: "Вернитесь в список или повторите загрузку.")
            Button("Повторить") { Task { await model.openGraph(slug: graphSlug, version: graphVersion) } }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var graphActions: some View {
        Menu {
            if editable {
                Button("Настройки графа", systemImage: "slider.horizontal.3") { showGraphInfo = true }
                Button("Создать узел", systemImage: "plus") { showAddNode = true }
            }
            if isOwner && !runActive && !model.factory.standaloneRunCommandPending {
                Button("Выбрать шаблон", systemImage: "square.on.square") {
                    Task {
                        await model.factory.loadTrainingTemplates()
                        showTemplates = true
                    }
                }
                if model.factory.template?.status == "draft" {
                    Button("Сохранить граф", systemImage: "checkmark") {
                        Task { await model.factory.publishDraft() }
                    }
                    .disabled(model.factory.loading)
                }
                Button("Импорт графа", systemImage: "square.and.arrow.down") { showImport = true }
            }
            if let text = model.factory.exportTemplateText {
                ShareLink(item: text) { Label("Экспорт", systemImage: "square.and.arrow.up") }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Действия графа")
    }

    private var header: some View {
        VStack(spacing: TFSpacing.xs) {
            if let description = model.factory.template?.description, !description.isEmpty {
                Text(description)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
            if let run = model.factory.detail?.run {
                Text(factoryRunStatusTitle(run.status))
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .accessibilityIdentifier("graph.standalone.runStatus")
                if let failure = run.error, !failure.isEmpty {
                    errorLine(failure).padding(.horizontal, TFSpacing.screenHorizontal)
                }
            }
            if let message = model.factory.error {
                errorLine(message)
                    .padding(.horizontal, 18)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 6)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Spacer(minLength: 6)
                if !selectedKey.isEmpty {
                    WorkflowChromeGroup {
                        WorkflowChromeSegment(title: "Настройки узла", symbol: "info.circle",
                                              identifier: "task.graph.inspector.open") {
                            nodeSheetID = NodeSheetID(id: selectedKey)
                        }
                    }
                    .fixedSize()
                    .offset(y: -72)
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
            [FactoryEdgeOps.add(from: from, to: to, when: when)]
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

    @ViewBuilder
    private func nodeSheet(key: String) -> some View {
        if let def = model.nodeDef(for: key) {
            let info = model.runInfo(for: key)
            FactoryNodeSheet(
                nodeKey: key, title: def.title, kind: def.kind, config: def.config,
                status: info.status, statusLabel: info.label, statusError: info.error, output: info.output,
                artifacts: info.artifacts, editable: editable,
                conditionLinks: model.canvasEdgeDefs.filter { $0.from == key }.map { edge in
                    FactoryConditionPresentation.Link(
                        title: model.nodeDef(for: edge.to)?.title ?? "Узел не найден",
                        when: edge.when, artifactKey: edge.artifactKey
                    )
                },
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

    private func duplicateNodes(_ keys: Set<String>) async -> String? {
        guard editable else { return "Граф сейчас недоступен для правки." }
        let originals = blueprintNodes.filter { keys.contains($0.key) }
        let result = await model.factory.duplicateNodes(keys)
        guard result.error == nil else { return result.error }
        var occupied = blueprintNodes.filter { !result.keyMap.values.contains($0.key) }
        for var copy in originals {
            guard let newKey = result.keyMap[copy.key] else { continue }
            let point = freeSlot(excluding: occupied)
            movedPositions[newKey] = point
            copy.position = point
            occupied.append(copy)
        }
        return nil
    }

}
