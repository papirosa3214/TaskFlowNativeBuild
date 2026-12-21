import SwiftUI
import Observation

/// Схема шаблона для экспорта: ровно тот JSON, который принимает импорт
/// (`POST /api/factories/templates`): slug, name, nodes, edges. Экспорт и
/// импорт ходят одним контрактом, поэтому выгруженное читается обратно.
struct FactoryTemplateExport: Encodable {
    let slug: String
    let name: String
    let description: String?
    let finishPolicy: String
    let nodes: [ApiFactoryNodeDef]
    let edges: [ApiFactoryEdgeDef]
    enum CodingKeys: String, CodingKey {
        case slug, name, description, nodes, edges
        case finishPolicy = "finish_policy"
    }

    init(slug: String, name: String, description: String? = nil, finishPolicy: String = "auto",
         nodes: [ApiFactoryNodeDef], edges: [ApiFactoryEdgeDef]) {
        self.slug = slug
        self.name = name
        self.description = description
        self.finishPolicy = finishPolicy
        self.nodes = nodes
        self.edges = edges
    }

    func text() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

enum FactoryGraphCatalog {
    // Серверный учебный каталог MAK-423 использует отдельный префикс.
    static func isTraining(_ slug: String) -> Bool { slug.hasPrefix("catalog_") }
    static func isTrainingTemplate(_ row: ApiFactoryTemplateSummary) -> Bool {
        row.status == "published" && isTraining(row.slug)
    }
    static func isPersonalGraph(_ row: ApiFactoryTemplateSummary) -> Bool {
        row.status == "published" && !isTraining(row.slug)
    }

    struct InvalidGraph: LocalizedError {
        var errorDescription: String? { "Не удалось прочитать схему графа" }
    }

    static func copyPayload(_ fields: [String: JSONValue], id: UUID = UUID()) -> [String: JSONValue] {
        var copy = fields
        ["id", "status", "created_by", "created_at", "updated_at"].forEach { copy.removeValue(forKey: $0) }
        copy["slug"] = .string("workflow-" + id.uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased())
        copy["version"] = .number(1)
        return copy
    }
}

enum FactoryFragmentCopy {
    static func operations(graph: [String: JSONValue], keyMap: [String: String]) -> [JSONValue] {
        let nodes: [JSONValue]
        let edges: [JSONValue]
        if case .array(let value) = graph["nodes"] { nodes = value } else { nodes = [] }
        if case .array(let value) = graph["edges"] { edges = value } else { edges = [] }
        let copiedNodes: [JSONValue] = nodes.compactMap { value in
            guard case .object(var node) = value, case .string(let key) = node["key"],
                  let newKey = keyMap[key], node["kind"] != .string("trigger") else { return nil }
            node["key"] = .string(newKey)
            return .object(["op": .string("add_node"), "node": .object(node)])
        }
        let copiedEdges: [JSONValue] = edges.compactMap { value in
            guard case .object(var edge) = value, case .string(let from) = edge["from"],
                  case .string(let to) = edge["to"], let newFrom = keyMap[from],
                  let newTo = keyMap[to] else { return nil }
            edge["from"] = .string(newFrom)
            edge["to"] = .string(newTo)
            return .object(["op": .string("add_edge"), "edge": .object(edge)])
        }
        return copiedNodes + copiedEdges
    }
}

/// Фабрика TaskFlow: данные рабочего процесса карточки — шаблоны, запуски,
/// снимок графа запуска. Экранные шторки живут рядом с полотном
/// (`WorkflowCanvas.swift`, `PlanWindow.swift`). Контракт —
/// `APIClient+Factory.swift` (`server/src/routes/factories.ts`).
@MainActor @Observable
final class FactoryWorkflowModel {
    var templates: [ApiFactoryTemplateSummary] = []
    var runs: [ApiFactoryRun] = []
    var detail: ApiFactoryRunDetail?
    var template: ApiFactoryTemplate?
    var loading = false
    var loaded = false
    var error: String?
    var chosenTemplate: String?
    private(set) var standaloneRunAvailable = false
    private(set) var standaloneRunCommandPending = false
    private let api = APIClient()

    var publishedTemplates: [ApiFactoryTemplateSummary] {
        templates.filter { $0.status == "published" }
    }

    var currentTemplateName: String {
        publishedTemplates.first(where: { $0.slug == chosenTemplate })?.name
            ?? publishedTemplates.first?.name ?? "Шаблон"
    }

    /// Имя для селектора шаблона: во время запуска показываем шаблон
    /// запущенного процесса, а не выбранный в списке.
    var displayedTemplateName: String {
        if runActive, let slug = detail?.run.templateSlug,
           let running = publishedTemplates.first(where: { $0.slug == slug }) {
            return running.name
        }
        return currentTemplateName
    }

    /// Текущий шаблон как JSON схемы для экспорта (slug/name/nodes/edges).
    var exportTemplateText: String? {
        guard let template else { return nil }
        return FactoryTemplateExport(
            slug: template.slug,
            name: template.name,
            description: template.description,
            finishPolicy: template.finishPolicy ?? "auto",
            nodes: template.nodes,
            edges: template.edges ?? []
        ).text()
    }

    /// Запуск идёт (или ждёт владельца): снимок графа неизменяем, правки —
    /// только в шаблон для следующего запуска.
    var runActive: Bool {
        guard let status = detail?.run.status else { return false }
        return ["queued", "running", "waiting_owner", "blocked"].contains(status)
    }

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
                chosenTemplate = templates.first(where: { $0.slug == chosenTemplate })?.slug
                    ?? publishedTemplates.first?.slug ?? templates.first?.slug
            }
            await loadTemplateDetail()
            loaded = true
        } catch {
            if error is CancellationError { return }
            self.error = error.localizedDescription
        }
    }

    /// Полотно самостоятельного графа: не загружает задачу или её запуски.
    func openGraph(slug: String, version: Int? = nil) async {
        error = nil
        template = nil
        do {
            let opened = try await api.factoryTemplate(slug: slug, version: version)
            guard !FactoryGraphCatalog.isTraining(slug),
                  opened.status == "published" || opened.status == "draft" else {
                error = "Этот граф нельзя открыть для правки"
                return
            }
            template = opened
            chosenTemplate = opened.slug
        } catch { self.error = error.localizedDescription }
    }

    func refreshStandaloneRun(slug: String, reset: Bool = false) async {
        if reset {
            standaloneRunAvailable = false
            detail = nil
            runs = []
        }
        guard !standaloneRunCommandPending, template?.slug == slug, template?.status == "published" else { return }
        do {
            let recent = try await api.standaloneFactoryRuns(slug: slug)
            let current: ApiFactoryRunDetail?
            if let latest = recent.first {
                current = try await api.factoryRunDetail(runId: latest.id)
            } else {
                current = nil
            }
            guard !Task.isCancelled, template?.slug == slug, !standaloneRunCommandPending else { return }
            standaloneRunAvailable = true
            detail = current
            runs = recent
        } catch {
            // Старый сервер не должен делать скрытую карточку: отката на старый POST нет.
            if reset && !Task.isCancelled { standaloneRunAvailable = false }
        }
    }

    func startStandaloneRun() async {
        guard let graph = template, graph.status == "published", standaloneRunAvailable,
              !runActive, !standaloneRunCommandPending else { return }
        standaloneRunCommandPending = true
        error = nil
        defer { standaloneRunCommandPending = false }
        do {
            let id = try await api.startStandaloneFactoryRun(slug: graph.slug, version: graph.version)
            detail = try await api.factoryRunDetail(runId: id)
        } catch { self.error = error.localizedDescription }
    }

    func stopStandaloneRun() async {
        guard let run = detail?.run, run.taskId == nil, runActive, !standaloneRunCommandPending else { return }
        standaloneRunCommandPending = true
        error = nil
        defer { standaloneRunCommandPending = false }
        do {
            try await api.cancelFactoryRun(runId: run.id)
            detail = try await api.factoryRunDetail(runId: run.id)
        } catch { self.error = error.localizedDescription }
    }

    var trainingTemplates: [ApiFactoryTemplateSummary] {
        templates.filter(FactoryGraphCatalog.isTrainingTemplate).latestBySlug
    }

    func loadTrainingTemplates() async {
        do { templates = try await api.factoryTemplates() }
        catch { self.error = error.localizedDescription }
    }

    private func rawGraph(slug: String, version: Int) async throws -> [String: JSONValue] {
        let raw: JSONValue = try await api.request(
            .get, "/factories/\(slug)", query: [URLQueryItem(name: "version", value: String(version))], caching: false
        )
        guard case .object(let fields) = raw else { throw FactoryGraphCatalog.InvalidGraph() }
        return fields
    }

    private func copyGraph(_ fields: [String: JSONValue]) async throws {
        let payload = FactoryGraphCatalog.copyPayload(fields)
        let draft = try await api.createFactoryTemplate(json: JSONEncoder().encode(JSONValue.object(payload)))
        template = draft
        chosenTemplate = draft.slug
    }

    func copyTrainingTemplate(_ slug: String) async {
        guard let source = trainingTemplates.first(where: { $0.slug == slug }) else { return }
        error = nil
        do { try await copyGraph(rawGraph(slug: source.slug, version: source.version)) }
        catch { self.error = error.localizedDescription }
    }

    func importDraft(_ text: String) async -> String? {
        do {
            let value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
            guard case .object(let fields) = value else { throw FactoryGraphCatalog.InvalidGraph() }
            try await copyGraph(fields)
            return nil
        } catch { return error.localizedDescription }
    }

    func publishDraft() async {
        guard let draft = template, draft.status == "draft", !FactoryGraphCatalog.isTraining(draft.slug),
              !loading else { return }
        loading = true
        defer { loading = false }
        do {
            try await api.publishFactoryTemplate(slug: draft.slug, version: draft.version)
            await openGraph(slug: draft.slug, version: draft.version)
        } catch { self.error = error.localizedDescription }
    }

    static func createGraph(name: String, description: String) async throws -> ApiFactoryTemplate {
        let api = APIClient()
        let slug = "workflow-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let body: JSONValue = .object([
            "slug": .string(slug), "name": .string(name), "description": .string(description),
            "finish_policy": .string("auto"),
            "nodes": .array([.object([
                "key": .string("trigger"), "kind": .string("trigger"), "title": .string("Триггер"),
                "config": .object([:]), "output_contract": .object([:]),
            ])]),
            "edges": .array([]),
        ])
        return try await api.createFactoryTemplate(json: JSONEncoder().encode(body))
    }

    func duplicateNodes(_ selected: Set<String>, taskID: String? = nil) async
        -> (keyMap: [String: String], error: String?) {
        guard let base = template, !runActive, !loading else {
            return ([:], "Граф сейчас недоступен для правки.")
        }
        guard !selected.isEmpty, base.nodes.count + selected.count <= BlueprintRules.maxNodes else {
            return ([:], "На полотне не хватает места для копии.")
        }
        guard selected.isSubset(of: Set(base.nodes.filter { $0.kind != .trigger }.map(\.key))) else {
            return ([:], "Триггер не дублируется.")
        }
        loading = true
        defer { loading = false }
        do {
            let raw = try await rawGraph(slug: base.slug, version: base.version)
            let keyMap = Dictionary(uniqueKeysWithValues: selected.sorted().map {
                ($0, "node_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased())
            })
            let operations = FactoryFragmentCopy.operations(graph: raw, keyMap: keyMap)
            guard operations.count >= keyMap.count, template?.id == base.id else {
                return ([:], "Граф изменился. Повторите дублирование.")
            }
            let saved = try await api.applyFactoryOps(
                slug: base.slug, baseVersion: base.version, ops: operations, publish: base.status != "draft"
            )
            template = saved
            return (keyMap, nil)
        } catch { return ([:], error.localizedDescription) }
    }

    func updateGraphInfo(name: String, description: String) async -> String? {
        guard let base = template else { return "Граф ещё не загружен" }
        do {
            var fields = try await rawGraph(slug: base.slug, version: base.version)
            fields.removeValue(forKey: "id")
            fields.removeValue(forKey: "status")
            fields["version"] = .number(Double(base.version + 1))
            fields["name"] = .string(name)
            fields["description"] = .string(description)
            let data = try JSONEncoder().encode(JSONValue.object(fields))
            let saved = try await api.createFactoryTemplate(json: data)
            if base.status != "draft" {
                try await api.publishFactoryTemplate(slug: saved.slug, version: saved.version)
                await openGraph(slug: saved.slug, version: saved.version)
            } else {
                template = saved
            }
            return nil
        } catch { return error.localizedDescription }
    }

    /// Обновить запуски и снимок последнего запуска без перезагрузки
    /// шаблонов — для опроса, пока запуск в очереди или в работе.
    func refresh(taskID: String) async {
        guard !loading else { return }
        do {
            let fresh = try await api.factoryRuns(taskId: taskID)
            runs = fresh
            if let latest = fresh.first {
                detail = try await api.factoryRunDetail(runId: latest.id)
            } else {
                detail = nil
            }
        } catch {
            if error is CancellationError { return }
        }
    }

    func chooseTemplate(_ slug: String) async {
        chosenTemplate = slug
        await loadTemplateDetail()
    }

    func loadTemplateDetail() async {
        guard let slug = chosenTemplate else { template = nil; return }
        do { template = try await api.factoryTemplate(slug: slug) } catch {
            if error is CancellationError { return }
            template = nil
            self.error = error.localizedDescription
        }
    }

    func start(taskID: String) async {
        guard let slug = chosenTemplate else { return }
        error = nil
        do {
            let version = template?.version ?? templates.first(where: { $0.slug == slug })?.version
            _ = try await api.startFactoryRun(slug: slug, taskId: taskID, version: version)
            await load(taskID: taskID)
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Импорт JSON-схемы: новая версия шаблона, сразу публикуем.
    func importSchema(_ text: String, taskID: String? = nil) async -> String? {
        guard let data = text.data(using: .utf8) else { return "Не удалось прочитать текст" }
        do {
            let template = try await api.createFactoryTemplate(json: data)
            try await api.publishFactoryTemplate(slug: template.slug, version: template.version)
            if let taskID {
                chosenTemplate = template.slug
                await load(taskID: taskID)
            } else {
                await openGraph(slug: template.slug)
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Пустой граф с одного узла «Триггер» — старт как Add first step в n8n:
    /// создаёт и публикует шаблон, выбирает его, канвас перегружается.
    func createBlankGraph(taskID: String) async -> String? {
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6).lowercased()
        let body: JSONValue = .object([
            "slug": .string("workflow-\(suffix)"),
            "version": .number(1),
            "name": .string("Рабочий процесс"),
            "finish_policy": .string("auto"),
            "nodes": .array([.object([
                "key": .string("trigger"),
                "kind": .string("trigger"),
                "title": .string("Триггер"),
                "config": .object([:]),
                "output_contract": .object([:]),
            ])]),
            "edges": .array([]),
        ])
        do {
            let data = try JSONEncoder().encode(body)
            let created = try await api.createFactoryTemplate(json: data)
            try await api.publishFactoryTemplate(slug: created.slug, version: created.version)
            chosenTemplate = created.slug
            await load(taskID: taskID)
            return nil
        } catch {
            self.error = error.localizedDescription
            return error.localizedDescription
        }
    }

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
            await loadTemplateDetail()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Правка выбранного шаблона операциями с полотна; новая версия публикуется.
    /// Возвращает nil при успехе или строку-причину.
    func applyOps(_ ops: [JSONValue], taskID: String? = nil) async -> String? {
        guard let slug = chosenTemplate, let version = template?.version else {
            return "Шаблон ещё не загружен"
        }
        error = nil
        do {
            let updated = try await api.applyFactoryOps(slug: slug, baseVersion: version, ops: ops,
                                                      publish: taskID != nil || template?.status != "draft")
            if let taskID { await load(taskID: taskID) } else { template = updated }
            return nil
        } catch {
            self.error = error.localizedDescription
            return error.localizedDescription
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

/// Selection only: previews load on demand and don't start a factory run.
struct FactoryTemplateCatalog: View {
    let templates: [ApiFactoryTemplateSummary]
    let selectedSlug: String?
    let onChoose: (String) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selecting = false
    @State private var details: [String: ApiFactoryTemplate] = [:]
    @State private var loading: Set<String> = []
    @State private var failed: Set<String> = []

    private var visibleTemplates: [ApiFactoryTemplateSummary] {
        FactoryTemplateCatalogPolicy.visible(templates, details: details, selectedSlug: selectedSlug)
    }

    private func load(_ template: ApiFactoryTemplateSummary) async {
        guard details[template.id] == nil, !loading.contains(template.id) else { return }
        loading.insert(template.id)
        failed.remove(template.id)
        defer { loading.remove(template.id) }
        do {
            details[template.id] = try await APIClient().factoryTemplate(slug: template.slug, version: template.version)
        } catch {
            if !Task.isCancelled { failed.insert(template.id) }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.md) {
                    if templates.isEmpty {
                        Text("Опубликованных шаблонов пока нет.")
                            .tfText(.body).foregroundStyle(Color.tfSub)
                    }
                    ForEach(visibleTemplates) { template in
                        FactoryTemplateCatalogCard(
                            summary: template,
                            selected: template.slug == selectedSlug,
                            detail: details[template.id],
                            failed: failed.contains(template.id),
                            load: { await load(template) },
                            choose: {
                                guard !selecting else { return }
                                selecting = true
                                Task {
                                    await onChoose(template.slug)
                                    dismiss()
                                }
                            }
                        )
                        .disabled(selecting)
                    }
                }
                .padding(TFSpacing.screenHorizontal)
            }
            .navigationTitle("Шаблоны графов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .tint(Color.tfText)
        .presentationDetents([.large])
    }
}

private struct FactoryTemplateCatalogCard: View {
    let summary: ApiFactoryTemplateSummary
    let selected: Bool
    let detail: ApiFactoryTemplate?
    let failed: Bool
    let load: () async -> Void
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.name).tfText(.body).fontWeight(.semibold)
                Spacer(minLength: TFSpacing.xs)
                if selected {
                    Image(systemName: "checkmark.circle.fill").accessibilityLabel("Текущий шаблон")
                }
            }
            if let description = summary.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty {
                Text(description).tfText(.meta).foregroundStyle(Color.tfSub)
            }
            if let detail {
                if detail.nodes.isEmpty {
                    Text(detail.kind == "script" ? "Сценарий выполняется скриптом, узлов на схеме нет." : "В этой схеме пока нет шагов.")
                        .tfText(.meta).foregroundStyle(Color.tfSub)
                } else {
                    FactoryTemplateThumbnail(template: detail)
                        .frame(height: 110)
                        .accessibilityHidden(true)
                }
                Text("\(detail.nodes.count) шагов · \((detail.edges ?? []).count) связей")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                if summary.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    let names = detail.nodes.prefix(4).map { $0.title.isEmpty ? $0.kind.title : $0.title }
                    if !names.isEmpty {
                        Text(names.joined(separator: " · ")).tfText(.meta).foregroundStyle(Color.tfSub)
                    }
                }
            } else if failed {
                Text("Не удалось загрузить схему.").tfText(.meta).foregroundStyle(Color.tfSub)
                Button("Повторить") { Task { await load() } }
            } else {
                TFLoading(.inline).accessibilityLabel("Загрузка мини-графа")
                    .frame(maxWidth: .infinity, minHeight: 75)
            }
            Button(selected ? "Текущий шаблон" : "Выбрать", action: choose)
                .buttonStyle(.bordered)
                .disabled(selected || detail == nil)
        }
        .padding(TFSpacing.md)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.xl))
        .task(id: summary.id) {
            if !failed { await load() }
        }
    }
}

private struct FactoryTemplateThumbnail: View {
    let template: ApiFactoryTemplate

    var body: some View {
        let edges = template.edges ?? []
        let keys = template.nodes.prefix(18).map(\.key)
        let levels = CoordinationBoard.levels(
            slots: keys,
            edges: edges.map { CoordinationBoard.Link(from: $0.from, to: $0.to) }
        )
        Canvas { context, size in
            var points: [String: CGPoint] = [:]
            for (row, level) in levels.enumerated() {
                let x = size.width * CGFloat(row + 1) / CGFloat(levels.count + 1)
                for (column, key) in level.enumerated() {
                    let y = size.height * CGFloat(column + 1) / CGFloat(level.count + 1)
                    points[key] = CGPoint(x: x, y: y)
                }
            }
            var connections = Path()
            for edge in edges {
                guard let from = points[edge.from], let to = points[edge.to] else { continue }
                connections.move(to: from)
                connections.addLine(to: to)
            }
            context.stroke(connections, with: .color(.tfSub), lineWidth: 1)
            for node in template.nodes.prefix(18) {
                guard let point = points[node.key] else { continue }
                let rect = CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18)
                context.fill(Path(roundedRect: rect, cornerRadius: TFRadius.sm), with: .color(.tfCardDeep))
                context.draw(context.resolve(Image(systemName: node.kind.symbol)),
                             in: CGRect(x: point.x - 5.5, y: point.y - 5.5, width: 11, height: 11))
            }
        }
        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.lg))
    }
}
