import Foundation

/// Чистый тред ChatV1: без комнат, участников и старого ACL.
/// Сервер отдаёт его из `GET /api/threads`.
public struct PureThread: Decodable, Identifiable, Hashable, Sendable {
    public let threadID: String
    public let title: String
    public let createdAt: String

    public var id: String { threadID }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Новый чат" : trimmed
    }

    enum CodingKeys: String, CodingKey {
        case threadID = "thread_id"
        case title
        case createdAt = "created_at"
    }
}

/// Сообщение чистого треда. `sequence` — позиция в треде для курсорной
/// догрузки (`before`/`after`); у старых ответов сервера может отсутствовать.
public struct PureThreadAttachment: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let fileName: String
    public let mime: String
    public let size: Int

    enum CodingKeys: String, CodingKey {
        case id, mime, size
        case fileName = "file_name"
    }
}

public struct PureThreadMessage: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let role: String
    public let text: String
    public let createdAt: String
    public let replyToMessageID: String?
    public let sequence: Int?
    public let attachments: [PureThreadAttachment]
    public let blocks: [JSONValue]?
    public let checklistState: [ChecklistItemState]?

    public var isUser: Bool { role == "user" }

    enum CodingKeys: String, CodingKey {
        case id, role, text, sequence
        case createdAt = "created_at"
        case replyToMessageID = "reply_to_message_id"
        case attachments, blocks
        case checklistState = "checklist_state"
    }
}

/// Страница истории чистого треда. `cursor` — sequence последнего сообщения
/// страницы (или `0` для пустого треда); `has_more` — есть ли ещё сообщения
/// в направлении запроса (`before` — старше, `after` — новее).
public struct PureThreadMessagesPage: Decodable, Sendable {
    public let threadID: String
    public let title: String?
    public let messages: [PureThreadMessage]
    public let cursor: Int
    public let hasMore: Bool

    enum CodingKeys: String, CodingKey {
        case threadID = "thread_id"
        case title, messages, cursor
        case hasMore = "has_more"
    }
}

/// Итог `POST /api/threads/:id/messages`: сервер сохраняет и сообщение
/// владельца, и ответ агента, и возвращает обе строки с одним `run_id`.
public struct PureThreadSendResult: Decodable, Sendable {
    public let threadID: String
    public let status: String
    public let message: PureThreadMessage?
    public let reply: PureThreadMessage?
    public let runID: String?
    public let sessionID: String?

    enum CodingKeys: String, CodingKey {
        case threadID = "thread_id"
        case status, message, reply
        case runID = "run_id"
        case sessionID = "session_id"
    }
}
