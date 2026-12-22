import Foundation

/// Фабрика TaskFlow: узловой рабочий процесс (MAK-408).
/// Контракт — `server/src/routes/factories.ts`, `server/src/lib/factoryTypes.ts`.
/// Виды узлов: trigger, context, script, skill, worker, condition, text, attachment.
public enum FactoryNodeKind: String, Codable, Sendable, CaseIterable {
    case trigger, context, script, skill, worker, condition, text, attachment, wait, merge, loop

    public var title: String {
        switch self {
        case .trigger: "Триггер"
        case .context: "Контекст"
        case .script: "Скрипт"
        case .skill: "Навык"
        case .worker: "Исполнитель"
        case .condition: "Условие"
        case .text: "Текст"
        case .attachment: "Вложение"
        case .wait: "Пауза"
        case .merge: "Слияние"
        case .loop: "Цикл"
        }
    }

    /// Человеческое описание вида: что делает узел этого вида.
    /// Показывается в выборе вида при добавлении узла на полотно.
    public var nodeDescription: String {
        switch self {
        case .trigger: "Точка входа процесса: запуск отдаёт входные данные остальным узлам графа."
        case .context: "Собирает контекст карточки и прикладывает его на вход следующим узлам."
        case .script: "Выполняет встроенную команду или git-команду и передаёт результат дальше."
        case .skill: "Запускает навык агента с заданными параметрами."
        case .worker: "Действие исполнителя: роль или агент выполняет работу по инструкции."
        case .condition: "Проверяет условие по результату предыдущего узла; дальше идут только совпавшие ветки."
        case .text: "Создаёт текстовый результат из шаблона и входных данных."
        case .attachment: "Прикладывает файлы и вложения карточки на вход следующим узлам."
        case .wait: "Пауза: ждёт заданное число секунд или до указанного времени."
        case .merge: "Сливает несколько параллельных веток в один вход дальше."
        case .loop: "Повторяет встроенный скрипт, пока не сбудется условие или не исчерпается лимит."
        }
    }

    public var symbol: String {
        switch self {
        case .trigger: "bolt.fill"
        case .context: "doc.text.magnifyingglass"
        case .script: "terminal"
        case .skill: "sparkles"
        case .worker: "person.crop.circle"
        case .condition: "arrow.triangle.branch"
        case .text: "text.alignleft"
        case .attachment: "paperclip"
        case .wait: "pause.circle"
        case .merge: "arrow.triangle.merge"
        case .loop: "arrow.2.squarepath"
        }
    }
}

public struct ApiFactoryNodeDef: Codable, Sendable, Hashable, Identifiable {
    public let key: String
    public let kind: FactoryNodeKind
    public let title: String
    public let config: JSONValue
    public let outputContract: JSONValue
    public var id: String { key }
    enum CodingKeys: String, CodingKey { case key, kind, title, config; case outputContract = "output_contract" }
}

public struct ApiFactoryEdgeDef: Codable, Sendable, Hashable {
    public let from: String
    public let to: String
    public let when: String
    public let artifactKey: String?
    enum CodingKeys: String, CodingKey { case from, to, when; case artifactKey = "artifact_key" }
}

public struct ApiFactoryTemplate: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let slug: String
    public let version: Int
    public let name: String
    public let description: String?
    public let status: String
    public let nodes: [ApiFactoryNodeDef]
    public let edges: [ApiFactoryEdgeDef]?
    public let finishPolicy: String?
    public let inputSchema: JSONValue?
    public let outputSchema: JSONValue?
    public let kind: String?
    public let script: JSONValue?
    enum CodingKeys: String, CodingKey {
        case id, slug, version, name, description, status, nodes, edges, kind, script
        case finishPolicy = "finish_policy"
        case inputSchema = "input_schema"
        case outputSchema = "output_schema"
    }
}

public struct ApiFactoryTemplateSummary: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let slug: String
    public let version: Int
    public let name: String
    public let description: String?
    public let status: String
    public let finishPolicy: String?
    enum CodingKeys: String, CodingKey {
        case id, slug, version, name, description, status
        case finishPolicy = "finish_policy"
    }
}

/// Каталог скрывает только проверенные точные копии опубликованной графовой схемы.
enum FactoryTemplateCatalogPolicy {
    static func visible(
        _ rows: [ApiFactoryTemplateSummary], details: [String: ApiFactoryTemplate], selectedSlug: String?
    ) -> [ApiFactoryTemplateSummary] {
        let priority = rows.sorted {
            let lhsSelected = $0.slug == selectedSlug
            let rhsSelected = $1.slug == selectedSlug
            if lhsSelected != rhsSelected { return lhsSelected }
            if $0.version != $1.version { return $0.version > $1.version }
            return $0.slug < $1.slug
        }
        var accepted: [ApiFactoryTemplate] = []
        var hidden: Set<String> = []
        for row in priority {
            guard let detail = details[row.id], detail.slug == row.slug, detail.version == row.version,
                  detail.status == "published", detail.kind == "dag", detail.script == nil else { continue }
            if accepted.contains(where: { sameGraph($0, detail) }) {
                hidden.insert(row.id)
            } else {
                accepted.append(detail)
            }
        }
        return rows.filter { !hidden.contains($0.id) }
    }

    private static func sameGraph(_ lhs: ApiFactoryTemplate, _ rhs: ApiFactoryTemplate) -> Bool {
        lhs.slug != rhs.slug
            && lhs.name == rhs.name && lhs.description == rhs.description
            && lhs.nodes == rhs.nodes && lhs.edges == rhs.edges
            && lhs.inputSchema == rhs.inputSchema && lhs.outputSchema == rhs.outputSchema
            && lhs.finishPolicy == rhs.finishPolicy
    }
}

public struct ApiFactoryRun: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let taskId: String?
    public let templateSlug: String
    public let templateVersion: Int
    public let status: String
    public let result: JSONValue?
    public let error: String?
    public let createdAt: String
    public let startedAt: String?
    public let finishedAt: String?
    enum CodingKeys: String, CodingKey {
        case id, status, result, error
        case taskId = "task_id"
        case templateSlug = "template_slug"
        case templateVersion = "template_version"
        case createdAt = "created_at"
        case startedAt = "started_at"
        case finishedAt = "finished_at"
    }
}

public struct ApiFactoryRunNode: Codable, Sendable, Hashable {
    public let nodeKey: String
    public let kind: FactoryNodeKind
    public let title: String
    public let config: JSONValue
    public let position: Int
    enum CodingKeys: String, CodingKey { case nodeKey = "node_key", kind, title, config, position }
}

public struct ApiFactoryRunEdge: Codable, Sendable, Hashable {
    public let fromNodeKey: String
    public let toNodeKey: String
    public let when: String
    public let artifactKey: String?
    enum CodingKeys: String, CodingKey {
        case fromNodeKey = "from_node_key", toNodeKey = "to_node_key", when
        case artifactKey = "artifact_key"
    }
}

public struct ApiFactoryNodeRun: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let nodeKey: String
    public let attempt: Int
    public let status: String
    public let output: JSONValue?
    public let error: String?
    enum CodingKeys: String, CodingKey { case id, attempt, status, output, error; case nodeKey = "node_key" }
}

public struct ApiFactoryArtifact: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let nodeKey: String
    public let artifactKey: String
    public let kind: String
    public let summary: String
    enum CodingKeys: String, CodingKey {
        case id, kind, summary
        case nodeKey = "node_key"
        case artifactKey = "artifact_key"
    }
}

public struct ApiFactoryRunDetail: Codable, Sendable, Hashable {
    public let run: ApiFactoryRun
    public let nodes: [ApiFactoryRunNode]
    public let edges: [ApiFactoryRunEdge]
    public let nodeRuns: [ApiFactoryNodeRun]
    public let artifacts: [ApiFactoryArtifact]
    enum CodingKeys: String, CodingKey {
        case run, nodes, edges, artifacts
        case nodeRuns = "node_runs"
    }
}

/// Навык, который фабрика реально может загрузить: её JSON-пакет или
/// навык из библиотеки на сервере (`GET /api/factories/skills`).
public struct ApiFactorySkill: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let category: String
    public let description: String
    public let descriptionRu: String?
    public let version: Int
    enum CodingKeys: String, CodingKey {
        case id, title, category, description, version
        case descriptionRu = "description_ru"
    }
    /// Русское описание, если сервер его знает; иначе исходное.
    public var humanDescription: String { descriptionRu ?? description }
}
