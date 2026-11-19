import Foundation

/// Маршрут сводки по исполнителям карточки.
///
/// Сервер .110 отдаёт всё нужное для окна исполнителя человеческим текстом
/// (роль, состояние, ожидания, вопросы роли, переписка по слоту) — телефон
/// ничего не разбирает (правка владельца 02.11.2026).
/// Контракт — `server/src/routes/coordination.ts`, эндпоинт
/// `GET /api/coordination/tasks/:id/executors` (PR #53).
public extension APIClient {

    /// Что сделали энричеры и эмбеддинги по задаче. Только для владельца.
    internal func taskContextObservability(taskId: String) async throws -> TaskContextObservability {
        try await request(.get, "/coordination/tasks/\(taskId)/context-observability")
    }

    /// `GET /api/coordination/tasks/:id/executors` — сводка по исполнителям.
    func taskExecutorSummary(taskId: String) async throws -> TaskExecutorSummary {
        try await request(.get, "/coordination/tasks/\(taskId)/executors")
    }

    /// Пакет интервалов шагов на список карточек: `GET /api/coordination/executors?ids=…`.
    /// Нужен строке плана в списке проекта: один запрос на экран, не N+1
    /// (контракт — `server/src/routes/coordination.ts:733`).
    struct ExecutorIntervalStep: Decodable, Sendable, Equatable, Identifiable {
        public let subtaskId: String?
        public let planNodeKey: String?
        public let role: String?
        public let roleTitle: String?
        public let state: String
        public let stateTitle: String?
        public let done: Bool
        public let skipped: Bool
        public let startedAt: String?
        public let endedAt: String?
        public var id: String { subtaskId ?? planNodeKey ?? UUID().uuidString }

        enum CodingKeys: String, CodingKey {
            case subtaskId = "subtask_id"
            case planNodeKey = "plan_node_key"
            case role
            case roleTitle = "role_title"
            case state
            case stateTitle = "state_title"
            case done, skipped
            case startedAt = "started_at"
            case endedAt = "ended_at"
        }
    }

    struct TaskExecutorIntervals: Decodable, Sendable, Equatable {
        public let taskId: String
        public let steps: [ExecutorIntervalStep]

        enum CodingKeys: String, CodingKey { case taskId = "task_id", steps }
    }

    struct ExecutorIntervalsResponse: Decodable, Sendable, Equatable {
        public let tasks: [TaskExecutorIntervals]
    }

    /// До 50 id за раз — ограничение сервера, больше он вернёт `too_many_ids`.
    func executorIntervals(taskIds: [String]) async throws -> [TaskExecutorIntervals] {
        let ids = Array(NSOrderedSet(array: taskIds).compactMap { $0 as? String }).prefix(50)
        guard !ids.isEmpty else { return [] }
        let response: ExecutorIntervalsResponse = try await request(
            .get,
            "/coordination/executors",
            query: [URLQueryItem(name: "ids", value: ids.joined(separator: ","))]
        )
        return response.tasks
    }
}
