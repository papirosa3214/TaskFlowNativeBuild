import SwiftUI
import Observation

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
    private let api = APIClient()

    var publishedTemplates: [ApiFactoryTemplateSummary] {
        templates.filter { $0.status == "published" }
    }

    var currentTemplateName: String {
        publishedTemplates.first(where: { $0.slug == chosenTemplate })?.name
            ?? publishedTemplates.first?.name ?? "Шаблон"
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
    func applyOps(_ ops: [JSONValue], taskID: String) async -> String? {
        guard let slug = chosenTemplate, let version = template?.version else {
            return "Шаблон ещё не загружен"
        }
        error = nil
        do {
            _ = try await api.applyFactoryOps(slug: slug, baseVersion: version, ops: ops)
            await load(taskID: taskID)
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
