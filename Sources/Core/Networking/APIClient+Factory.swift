import Foundation

// Фабрика TaskFlow: шаблоны-графы, запуски, импорт схемы (MAK-408).
// Контракт — `server/src/routes/factories.ts`.

private struct FactoryTemplatesEnvelope: Decodable { let templates: [ApiFactoryTemplateSummary] }
private struct FactorySkillsEnvelope: Decodable { let skills: [ApiFactorySkill] }
private struct FactoryRunsEnvelope: Decodable { let runs: [ApiFactoryRun] }
private struct FactoryPublishResult: Decodable { let slug: String; let version: Int; let status: String }
private struct FactoryStartResult: Decodable { let taskId: String?; let runId: String; let status: String
    enum CodingKeys: String, CodingKey { case taskId = "task_id", runId = "run_id", status }
}

public extension APIClient {
    /// `GET /api/factories` — опубликованные шаблоны фабрики.
    func factoryTemplates() async throws -> [ApiFactoryTemplateSummary] {
        let env: FactoryTemplatesEnvelope = try await request(.get, "/factories")
        return env.templates
    }

    /// `GET /api/factories/skills` — навыки, которые фабрика может загрузить:
    /// её собственные пакеты и библиотека навыков на сервере.
    func factorySkills() async throws -> [ApiFactorySkill] {
        let env: FactorySkillsEnvelope = try await request(.get, "/factories/skills")
        return env.skills
    }

    /// `GET /api/factories/:slug` — шаблон целиком: узлы, рёбра, контракты.
    func factoryTemplate(slug: String, version: Int? = nil) async throws -> ApiFactoryTemplate {
        var query: [URLQueryItem] = []
        if let version { query.append(URLQueryItem(name: "version", value: String(version))) }
        return try await request(.get, "/factories/\(slug)", query: query)
    }

    /// `POST /api/factories/templates` — импорт схемы (JSON шаблона) как новой версии.
    func createFactoryTemplate(json: Data) async throws -> ApiFactoryTemplate {
        let body: JSONValue
        do { body = try JSONDecoder().decode(JSONValue.self, from: json) } catch {
            throw APIError.decoding(error)
        }
        return try await request(.post, "/factories/templates", body: body)
    }

    /// `POST /api/factories/:slug/ops` — правка узлов/рёбер шаблона операциями;
    /// результат сохраняется новой опубликованной версией.
    func applyFactoryOps(slug: String, baseVersion: Int, ops: [JSONValue], publish: Bool = true) async throws -> ApiFactoryTemplate {
        struct Body: Encodable { let base_version: Int; let ops: [JSONValue]; let publish: Bool }
        return try await request(.post, "/factories/\(slug)/ops", body: Body(base_version: baseVersion, ops: ops, publish: publish))
    }

    /// `POST /api/factories/:slug/publish` — опубликовать версию шаблона.
    func publishFactoryTemplate(slug: String, version: Int) async throws {
        struct Body: Encodable { let version: Int }
        let _: FactoryPublishResult = try await request(.post, "/factories/\(slug)/publish", body: Body(version: version))
    }

    /// `POST /api/factories/:slug/runs` — запустить шаблон (и привязать к задаче). Возвращает id запуска.
    func startFactoryRun(slug: String, taskId: String?, version: Int? = nil, input: [String: String] = [:]) async throws -> String {
        struct Body: Encodable {
            let task_id: String?
            let version: Int?
            let input: [String: String]
        }
        let result: FactoryStartResult = try await request(.post, "/factories/\(slug)/runs",
                                 body: Body(task_id: taskId, version: version, input: input))
        return result.runId
    }

    /// Самостоятельные запуски: этот путь не создаёт и не принимает задачу.
    func standaloneFactoryRuns(slug: String) async throws -> [ApiFactoryRun] {
        let response: FactoryRunsEnvelope = try await request(.get, "/factories/\(slug)/standalone-runs", caching: false)
        return response.runs
    }

    func startStandaloneFactoryRun(slug: String, version: Int) async throws -> String {
        struct Body: Encodable { let version: Int }
        let started: FactoryStartResult = try await request(
            .post, "/factories/\(slug)/standalone-runs", body: Body(version: version),
            headers: ["Idempotency-Key": UUID().uuidString]
        )
        return started.runId
    }

    /// `GET /api/tasks/:id/factory-runs` — запуски фабрики карточки (новые первыми).
    func factoryRuns(taskId: String) async throws -> [ApiFactoryRun] {
        let env: FactoryRunsEnvelope = try await request(.get, "/tasks/\(taskId)/factory-runs")
        return env.runs
    }

    /// `GET /api/factory-runs/:runId` — снимок графа запуска и статусы попыток.
    func factoryRunDetail(runId: String) async throws -> ApiFactoryRunDetail {
        try await request(.get, "/factory-runs/\(runId)")
    }

    /// `POST /api/factory-runs/:runId/cancel`.
    func cancelFactoryRun(runId: String) async throws {
        let _: JSONValue = try await request(.post, "/factory-runs/\(runId)/cancel")
    }

    /// `POST /api/factory-runs/:runId/decision` — решение владельца по waiting_owner.
    func decideFactoryRun(runId: String, approve: Bool, comment: String? = nil) async throws {
        struct Body: Encodable { let decision: String; let comment: String? }
        let _: JSONValue = try await request(.post, "/factory-runs/\(runId)/decision",
                                             body: Body(decision: approve ? "approve" : "reject", comment: comment))
    }
}
