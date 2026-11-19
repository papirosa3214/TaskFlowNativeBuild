import Foundation

/// `ApiTaskEvent` — журнал задачи (`task_events`), spec/API.md §3.8. Только
/// INSERT/SELECT сервером. `kind` — открытый список строк (`"claimed" |
/// "state_changed" | ...`), разбирается как `String`, не `enum`.
public struct ApiTaskEvent: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public let taskId: String?
    /// `nil` = системная запись, не действие конкретного пользователя.
    public let actorId: String?
    /// Имя автора — сервер присылает его JOIN'ом по `users`. `nil` у
    /// системной записи: тогда в ленте пишется «Система».
    public let actorName: String?
    public let kind: String
    public let field: String?
    public let fromValue: String?
    public let toValue: String?
    public let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case taskId = "task_id"
        case actorId = "actor_id"
        case actorName = "actor_name"
        case kind, field
        case fromValue = "from_value"
        case toValue = "to_value"
        case createdAt = "created_at"
    }

    public var createdAtDate: Date? { DateFormats.sqliteUTC(createdAt) }
}

extension ApiTaskEvent {
    /// `id` в журнале бывает пустым: сервер пишет служебные записи
    /// (`chat_session_bump` — `runtime/chatQueue.ts`, `status_changed`)
    /// запросом `INSERT INTO task_events (id, …) VALUES (NULL, …)`. Строгий
    /// `String` на таком поле ронял декодирование ВСЕЙ карточки — владелец
    /// 19.11.2026 видел карточку из «Состояния системы» с пустыми названием и
    /// описанием: она приходит с тремя такими записями. Пропуск записи терял
    /// бы и сведения, а журналу нужен лишь ключ строки, поэтому ключ строится
    /// из содержимого самой записи (у одной задачи такие наборы не
    /// повторяются — проверено по боевой базе: 128 записей без `id`, ни одной
    /// пары с совпадающим содержимым).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let taskId = try c.decodeIfPresent(String.self, forKey: .taskId)
        let kind = try c.decode(String.self, forKey: .kind)
        let field = try c.decodeIfPresent(String.self, forKey: .field)
        let fromValue = try c.decodeIfPresent(String.self, forKey: .fromValue)
        let toValue = try c.decodeIfPresent(String.self, forKey: .toValue)
        let createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        let id = try c.decodeIfPresent(String.self, forKey: .id) ?? [
            "event", taskId ?? "-", kind, field ?? "-",
            fromValue ?? "-", toValue ?? "-", createdAt ?? "-",
        ].joined(separator: ":")
        self.init(
            id: id,
            taskId: taskId,
            actorId: try c.decodeIfPresent(String.self, forKey: .actorId),
            actorName: try c.decodeIfPresent(String.self, forKey: .actorName),
            kind: kind,
            field: field,
            fromValue: fromValue,
            toValue: toValue,
            createdAt: createdAt
        )
    }
}
