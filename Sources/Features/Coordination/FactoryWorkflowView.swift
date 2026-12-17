import SwiftUI
import Observation

/// Фабрика TaskFlow на экране «Рабочий процесс» карточки: граф узлов разных
/// видов, шаблоны, импорт JSON-схемы и запуск. Контракт — `APIClient+Factory.swift`.
@MainActor @Observable
final class FactoryWorkflowModel {
    var templates: [ApiFactoryTemplateSummary] = []
    var runs: [ApiFactoryRun] = []
    var detail: ApiFactoryRunDetail?
    var loading = false
    var loaded = false
    var error: String?
    var chosenTemplate: String?
    private let api = APIClient()

    func load(taskID: String) async {
        guard !loading else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            templates = try await api.factoryTemplates()
            let fresh = try await api.factoryRuns(taskId: taskID)
            runs = fresh
            if let latest = fresh.first {
                detail = try await api.factoryRunDetail(runId: latest.id)
            } else {
                detail = nil
            }
            if chosenTemplate == nil {
                chosenTemplate = templates.first(where: { $0.status == "published" })?.slug ?? templates.first?.slug
            }
            loaded = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start(taskID: String) async {
        guard let slug = chosenTemplate else { return }
        error = nil
        do {
            let version = templates.first(where: { $0.slug == slug })?.version
            _ = try await api.startFactoryRun(slug: slug, taskId: taskID, version: version)
            await load(taskID: taskID)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Импорт JSON-схемы: новая версия шаблона, сразу публикуем.
    func importSchema(_ text: String, taskID: String) async -> String? {
        guard let data = text.data(using: .utf8) else { return "Не удалось прочитать текст" }
        do {
            let template = try await api.createFactoryTemplate(json: data)
            try await api.publishFactoryTemplate(slug: template.slug, version: template.version)
            chosenTemplate = template.slug
            await load(taskID: taskID)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Загрузить выбранный шаблон целиком и сохранить его правку операциями (новая версия).
    func loadTemplate(slug: String) async -> ApiFactoryTemplate? {
        error = nil
        do { return try await api.factoryTemplate(slug: slug) } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func saveTemplate(slug: String, baseVersion: Int, ops: [JSONValue]) async -> Bool {
        error = nil
        do {
            _ = try await api.applyFactoryOps(slug: slug, baseVersion: baseVersion, ops: ops)
            templates = try await api.factoryTemplates()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    func cancelRun(_ run: ApiFactoryRun, taskID: String) async {
        error = nil
        do {
            try await api.cancelFactoryRun(runId: run.id)
            await load(taskID: taskID)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func decide(_ run: ApiFactoryRun, approve: Bool, taskID: String) async {
        error = nil
        do {
            try await api.decideFactoryRun(runId: run.id, approve: approve)
            await load(taskID: taskID)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension FactoryWorkflowModel {
    /// Уровни графа: узлы без входящих рёбер — первые. Циклы (как в n8n) не ломают раскладку.
    static func levels(nodes: [ApiFactoryRunNode], edges: [ApiFactoryRunEdge]) -> [[ApiFactoryRunNode]] {
        let keys = nodes.map(\.nodeKey)
        var indegree = Dictionary(uniqueKeysWithValues: keys.map { ($0, 0) })
        var next: [String: [String]] = Dictionary(uniqueKeysWithValues: keys.map { ($0, []) })
        for edge in edges where indegree[edge.fromNodeKey] != nil && indegree[edge.toNodeKey] != nil {
            indegree[edge.toNodeKey, default: 0] += 1
            next[edge.fromNodeKey, default: []].append(edge.toNodeKey)
        }
        var level: [String: Int] = [:]
        var queue = keys.filter { (indegree[$0] ?? 0) == 0 }.sorted()
        for key in keys where indegree[key] == 0 && !queue.contains(key) { queue.append(key) }
        while !queue.isEmpty {
            let key = queue.removeFirst()
            let current = level[key] ?? 0
            for to in next[key] ?? [] {
                level[to] = max(level[to] ?? 0, current + 1)
                indegree[to, default: 0] -= 1
                if indegree[to] == 0 { queue.append(to) }
            }
        }
        let grouped = Dictionary(grouping: nodes, by: { level[$0.nodeKey] ?? 0 })
        return grouped.keys.sorted().map { key in
            (grouped[key] ?? []).sorted { $0.position < $1.position || ($0.position == $1.position && $0.nodeKey < $1.nodeKey) }
        }
    }
}

struct FactoryWorkflowView: View {
    let taskID: String
    let model: FactoryWorkflowModel
    var embedded = true

    @Environment(SessionStore.self) private var session
    @State private var showImport = false
    @State private var importText = ""
    @State private var showEditor = false

    private var isOwner: Bool { session.currentUser?.role == .owner }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            header
            if let detail = model.detail {
                graph(detail)
                footer(detail)
            } else if model.loading && !model.loaded {
                TFLoading(.inline).frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Text("Рабочего процесса ещё нет. Выберите шаблон или импортируйте схему.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            if let error = model.error {
                TFErrorBanner(error, variant: .block)
            }
        }
        .tfSheet(isPresented: $showImport) { importSheet }
        .tfSheet(isPresented: $showEditor) {
            FactoryTemplateEditorSheet(model: model, slug: model.chosenTemplate ?? "") { showEditor = false }
        }
        .task(id: taskID) { await model.load(taskID: taskID) }
    }

    private var publishedTemplates: [ApiFactoryTemplateSummary] {
        model.templates.filter { $0.status == "published" }
    }

    private var header: some View {
        HStack(spacing: TFSpacing.sm) {
            Text("Рабочий процесс")
                .tfText(.title)
                .foregroundStyle(Color.tfText)
            Spacer()
            if isOwner {
                Menu {
                    ForEach(publishedTemplates) { template in
                        Button("\(template.name) · v\(template.version)") { model.chosenTemplate = template.slug }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(currentTemplateName)
                        Image(systemName: "chevron.down")
                    }
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
                    .padding(.horizontal, TFSpacing.sm)
                    .padding(.vertical, 6)
                    .background(Color.tfCard2, in: Capsule())
                }
                .accessibilityIdentifier("factory.template.pick")
                Button { showEditor = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .frame(width: 32, height: 32)
                        .foregroundStyle(Color.tfText)
                        .background(Color.tfCard2, in: Circle())
                }
                .accessibilityLabel("Редактор шаблона")
                .accessibilityIdentifier("factory.editor")
                Button { showImport = true } label: {
                    Image(systemName: "square.and.arrow.down")
                        .frame(width: 32, height: 32)
                        .foregroundStyle(Color.tfText)
                        .background(Color.tfCard2, in: Circle())
                }
                .accessibilityLabel("Импорт схемы")
                .accessibilityIdentifier("factory.import")
            }
        }
    }

    private var currentTemplateName: String {
        publishedTemplates.first(where: { $0.slug == model.chosenTemplate })?.name
            ?? publishedTemplates.first?.name ?? "Шаблон"
    }

    private func graph(_ detail: ApiFactoryRunDetail) -> some View {
        let columns = FactoryWorkflowModel.levels(nodes: detail.nodes, edges: detail.edges)
        let latest = latestRuns(detail)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: TFSpacing.md) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(spacing: TFSpacing.sm) {
                        ForEach(column, id: \.nodeKey) { node in
                            nodeCard(node, run: latest[node.nodeKey])
                        }
                    }
                }
            }
            .padding(TFSpacing.sm)
        }
        .background {
            ZStack {
                Color.tfCardDeep
                WorkflowGridBackground()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
        .accessibilityIdentifier("factory.graph")
    }

    private func latestRuns(_ detail: ApiFactoryRunDetail) -> [String: ApiFactoryNodeRun] {
        var map: [String: ApiFactoryNodeRun] = [:]
        for run in detail.nodeRuns where run.attempt >= (map[run.nodeKey]?.attempt ?? 0) {
            map[run.nodeKey] = run
        }
        return map
    }

    private func nodeCard(_ node: ApiFactoryRunNode, run: ApiFactoryNodeRun?) -> some View {
        let status = run?.status ?? "queued"
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: node.kind.symbol)
                    .foregroundStyle(statusTint(status))
                Text(node.title)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(3)
            }
            Text(run == nil ? node.kind.title : "\(node.kind.title) · \(statusTitle(status))")
                .tfText(.caption)
                .foregroundStyle(run == nil ? Color.tfDim : statusTint(status))
        }
        .padding(TFSpacing.sm)
        .frame(width: 170, alignment: .leading)
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous)
            .stroke(Color.tfStroke, lineWidth: 1))
        .accessibilityIdentifier("factory.node.\(node.nodeKey)")
    }

    private func statusTint(_ status: String) -> Color {
        switch status {
        case "succeeded": .tfGreen
        case "running": .tfBlue
        case "review": .tfPurple
        case "blocked", "failed": .tfOrange
        case "waiting", "queued": .tfTeal
        default: .tfDim
        }
    }

    private func statusTitle(_ status: String) -> String {
        switch status {
        case "succeeded": "Готово"
        case "running": "В работе"
        case "waiting": "Ждёт"
        case "queued": "В очереди"
        case "blocked": "Заблокирован"
        case "failed": "Ошибка"
        case "skipped": "Пропущен"
        case "cancelled": "Отменён"
        default: status
        }
    }

    @ViewBuilder
    private func footer(_ detail: ApiFactoryRunDetail) -> some View {
        let run = detail.run
        HStack(spacing: TFSpacing.sm) {
            Text("Запуск · \(statusTitle(run.status))")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            Spacer()
            if isOwner, run.status == "waiting_owner" {
                Button("Отклонить") { Task { await model.decide(run, approve: false, taskID: taskID) } }
                    .buttonStyle(.bordered)
                Button("Одобрить") { Task { await model.decide(run, approve: true, taskID: taskID) } }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.tfGreen)
            }
            if isOwner, ["queued", "running", "blocked", "waiting_owner"].contains(run.status) {
                Button("Отменить") { Task { await model.cancelRun(run, taskID: taskID) } }
                    .buttonStyle(.bordered)
                    .tint(Color.tfOrange)
            }
        }
        if isOwner, run.status != "running" && run.status != "queued" {
            Button("Запустить «\(currentTemplateName)»") {
                Task { await model.start(taskID: taskID) }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.tfBlue)
            .accessibilityIdentifier("factory.start")
        }
    }

    private var importSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text("Вставьте JSON шаблона: slug, version, name, nodes с kind, edges. Сервер проверит граф и сохранит новую версию.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                TextEditor(text: $importText)
                    .tfText(.meta)
                    .scrollContentBackground(.hidden)
                    .padding(TFSpacing.xs)
                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                    .accessibilityIdentifier("factory.import.text")
                if let error = model.error {
                    TFErrorBanner(error, variant: .block)
                }
            }
            .padding(TFSpacing.screenHorizontal)
            .tfScreenBackground()
            .navigationTitle("Импорт схемы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { showImport = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Импортировать") {
                        Task {
                            let trimmed = importText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            if let failure = await model.importSchema(trimmed, taskID: taskID) {
                                model.error = failure
                            } else {
                                importText = ""
                                showImport = false
                            }
                        }
                    }
                    .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("factory.import.submit")
                }
            }
        }
    }
}

/// Редактор узлов шаблона фабрики: вид узла, название, добавление и удаление.
/// Сохраняется операциями `POST /api/factories/:slug/ops` новой версией шаблона.
private struct FactoryTemplateEditorSheet: View {
    let model: FactoryWorkflowModel
    let slug: String
    let onClose: () -> Void

    struct DraftNode: Identifiable, Equatable {
        let id = UUID()
        let key: String
        var kind: FactoryNodeKind
        var title: String
        var config: [String: JSONValue]
        let existed: Bool
        let originalKind: FactoryNodeKind
        let originalTitle: String
        let originalConfig: [String: JSONValue]
    }

    @State private var nodes: [DraftNode] = []
    @State private var baseVersion: Int?
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var nextKey = 1

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if loading {
                        TFLoading(.inline).frame(maxWidth: .infinity, minHeight: 80)
                    } else {
                        ForEach($nodes) { $node in
                            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                TextField("Название узла", text: $node.title)
                                    .tfText(.body)
                                    .foregroundStyle(Color.tfText)
                                    .padding(TFSpacing.sm)
                                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                                    .accessibilityIdentifier("factory.editor.title.\(node.key)")
                                HStack(spacing: TFSpacing.sm) {
                                    Image(systemName: node.kind.symbol)
                                        .foregroundStyle(Color.tfSub)
                                    Menu {
                                        ForEach(FactoryNodeKind.allCases, id: \.self) { kind in
                                            Button(kind.title) { node.kind = kind }
                                        }
                                    } label: {
                                        Text("Вид: \(node.kind.title)")
                                            .tfText(.meta)
                                            .foregroundStyle(Color.tfText)
                                    }
                                    .accessibilityIdentifier("factory.editor.kind.\(node.key)")
                                    Spacer()
                                    Button(role: .destructive) {
                                        nodes.removeAll { $0.id == node.id }
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundStyle(Color.tfOrange)
                                    }
                                    .accessibilityLabel("Удалить узел \(node.title)")
                                }
                                kindFields($node)
                            }
                            .padding(TFSpacing.sm)
                            .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                        }
                        Button("Добавить узел") {
                            let key = "node_\(nextKey)"
                            nextKey += 1
                            nodes.append(DraftNode(key: key, kind: .worker, title: "Новый этап", config: [:], existed: false,
                                                   originalKind: .worker, originalTitle: "Новый этап", originalConfig: [:]))
                        }
                        .buttonStyle(.bordered)
                        .tint(Color.tfBlue)
                        .accessibilityIdentifier("factory.editor.add")
                    }
                    if let message = error ?? model.error {
                        TFErrorBanner(message, variant: .block)
                    }
                }
                .padding(TFSpacing.screenHorizontal)
            }
            .tfScreenBackground()
            .navigationTitle("Узлы шаблона")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { onClose() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") { Task { await save() } }
                        .disabled(loading || saving || baseVersion == nil)
                        .accessibilityIdentifier("factory.editor.save")
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        guard !slug.isEmpty else { loading = false; error = "Сначала выберите шаблон"; return }
        loading = true
        defer { loading = false }
        guard let template = await model.loadTemplate(slug: slug) else { return }
        baseVersion = template.version
        nodes = template.nodes.map { DraftNode(key: $0.key, kind: $0.kind, title: $0.title,
                                               config: configDict($0.config), existed: true,
                                               originalKind: $0.kind, originalTitle: $0.title,
                                               originalConfig: configDict($0.config)) }
        originalNodes = template.nodes.map { (key: $0.key, kind: $0.kind, title: $0.title) }
    }

    private func save() async {
        guard let baseVersion else { return }
        saving = true
        error = nil
        defer { saving = false }
        var ops: [JSONValue] = []
        let currentKeys = Set(nodes.map(\.key))
        for node in nodes {
            if !node.existed {
                ops.append(.object([
                    "op": .string("add_node"),
                    "node": .object([
                        "key": .string(node.key),
                        "kind": .string(node.kind.rawValue),
                        "title": .string(node.title),
                        "config": .object(node.config),
                        "output_contract": .object([:]),
                    ]),
                ]))
            } else if node.kind != node.originalKind || node.title != node.originalTitle || node.config != node.originalConfig {
                var patch: [String: JSONValue] = [
                    "kind": .string(node.kind.rawValue),
                    "title": .string(node.title),
                ]
                if node.config != node.originalConfig { patch["config"] = .object(node.config) }
                ops.append(.object([
                    "op": .string("update_node"),
                    "key": .string(node.key),
                    "patch": .object(patch),
                ]))
            }
        }
        for original in originalNodes where !currentKeys.contains(original.key) {
            ops.append(.object(["op": .string("remove_node"), "key": .string(original.key)]))
        }
        if ops.isEmpty { onClose(); return }
        let ok = await model.saveTemplate(slug: slug, baseVersion: baseVersion, ops: ops)
        if ok { onClose() } else { error = model.error }
    }

    /// Поля конфига под вид узла. Остальные ключи конфига не трогаются и уходят на сервер как есть.
    @ViewBuilder
    private func kindFields(_ node: Binding<DraftNode>) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            switch node.wrappedValue.kind {
            case .script:
                configField(node, key: "builtin", placeholder: "Встроенный скрипт (builtin)")
                configField(node, key: "command", placeholder: "Команда: git log -1", isCommand: true)
            case .wait:
                configField(node, key: "seconds", placeholder: "Секунды паузы (0–300)", isNumber: true)
            case .loop:
                configField(node, key: "builtin", placeholder: "Скрипт цикла (builtin)")
                configField(node, key: "max_iterations", placeholder: "Макс. итераций", isNumber: true)
            case .condition:
                configField(node, key: "path", placeholder: "Поле (path)")
                configField(node, key: "op", placeholder: "Операция: exists, equals, non_empty…")
                configField(node, key: "expected", placeholder: "Ожидаемое значение")
            case .skill:
                configField(node, key: "skill_id", placeholder: "Навык (skill_id)")
            case .worker:
                configField(node, key: "skill_id", placeholder: "Навык (skill_id)")
                configField(node, key: "instruction", placeholder: "Инструкция")
            case .text:
                configField(node, key: "text", placeholder: "Текст узла")
            case .trigger, .context, .merge, .attachment:
                EmptyView()
            }
        }
    }

    private func configField(_ node: Binding<DraftNode>, key: String, placeholder: String,
                             isNumber: Bool = false, isCommand: Bool = false) -> some View {
        TextField(placeholder, text: configBinding(node, key: key, isNumber: isNumber, isCommand: isCommand))
            .tfText(.body)
            .foregroundStyle(Color.tfText)
            .padding(TFSpacing.sm)
            .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
            .accessibilityIdentifier("factory.editor.config.\(node.wrappedValue.key).\(key)")
    }

    private func configBinding(_ node: Binding<DraftNode>, key: String, isNumber: Bool, isCommand: Bool) -> Binding<String> {
        Binding(
            get: {
                switch node.wrappedValue.config[key] {
                case .string(let value): return value
                case .number(let value): return String(Int(value))
                case .array(let parts):
                    return parts.compactMap { part -> String? in
                        if case .string(let value) = part { return value }
                        return nil
                    }.joined(separator: " ")
                default: return ""
                }
            },
            set: { raw in
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    node.wrappedValue.config[key] = nil
                } else if isCommand {
                    node.wrappedValue.config[key] = .array(
                        value.split(whereSeparator: { $0.isWhitespace }).map { .string(String($0)) })
                } else if isNumber, let number = Double(value) {
                    node.wrappedValue.config[key] = .number(number)
                } else {
                    node.wrappedValue.config[key] = .string(value)
                }
            })
    }

    private func configDict(_ value: JSONValue) -> [String: JSONValue] {
        if case .object(let dict) = value { return dict }
        return [:]
    }

    @State private var originalNodes: [(key: String, kind: FactoryNodeKind, title: String)] = []
}
