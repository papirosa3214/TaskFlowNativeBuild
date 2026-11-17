import Foundation
import NewChatCore

/// Загрузка сохранённой истории чата в канонический вид v1.
///
/// Сервер отдаёт историю в прежней форме (`id`, `text`, …). Это ЧТЕНИЕ уже
/// сохранённых строк: адаптер один раз переводит их в `ChatMessageV1`, чтобы
/// экран имел один формат сообщения — v1. Текст берётся только из `text`
/// строки как Markdown; прежние серверные `blocks` — данные других
/// потребителей, а не повод строить на телефоне вторую раскладку. Обратно на
/// сервер ничего не уходит, второго формата на запись нет.
enum ChatV1HistoryLoading {
    /// Сколько сохранённых сообщений просим за один раз.
    static let pageSize = 200

    /// Загрузить историю чата.
    /// - Parameters:
    ///   - chatID: чат, чью историю читаем.
    ///   - roleMemberIDs: идентификаторы участников-ролей: их реплики —
    ///     ответ роли, остальные — владелец.
    ///   - api: клиент сети приложения.
    static func load(chatID: String, roleMemberIDs: Set<String>, api: APIClient) async throws -> [ChatMessageV1] {
        let page = try await api.roleChatMessagesPage(id: chatID, limit: pageSize)
        return try messages(from: page.data, chatID: chatID, roleMemberIDs: roleMemberIDs)
    }

    /// Разобрать тело ответа `GET /chats/:id/messages` в сообщения v1.
    /// Порядок строк сохраняется как есть: сервер отдаёт историю по возрастанию.
    static func messages(from data: Data, chatID: String, roleMemberIDs: Set<String>) throws -> [ChatMessageV1] {
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        return envelope.messages.map { row in
            message(from: row, chatID: chatID, roleMemberIDs: roleMemberIDs)
        }
    }

    // MARK: - Прежняя форма строки

    private struct Envelope: Decodable {
        let messages: [StoredRow]
    }

    /// Поля сохранённой строки, которые нужны сообщению v1. Остальное
    /// (вложения, шаги, вопросы) вернут отдельные шаги работы, не этот файл.
    private struct StoredRow: Decodable {
        let id: String
        let chatID: String?
        let fromUserID: String?
        let text: String?
        let kind: String?
        let sequence: Int?

        enum CodingKeys: String, CodingKey {
            case id
            case chatID = "chat_id"
            case fromUserID = "from_user_id"
            case text
            case kind
            case sequence
        }
    }

    // MARK: - Нормализация

    /// Одна сохранённая строка → одно сообщение v1, уже готовое к показу:
    /// блоки полные, статус терминальный, позиция — порядковый номер строки.
    private static func message(from row: StoredRow, chatID: String, roleMemberIDs: Set<String>) -> ChatMessageV1 {
        let role = role(of: row, roleMemberIDs: roleMemberIDs)
        return ChatMessageV1(
            schemaVersion: 1,
            conversationID: row.chatID ?? chatID,
            messageID: row.id,
            revision: 1,
            eventSeq: max(row.sequence ?? 0, 0),
            role: role,
            status: .complete,
            origin: origin(for: role),
            blocks: blocks(of: row)
        )
    }

    private static func role(of row: StoredRow, roleMemberIDs: Set<String>) -> MessageRoleV1 {
        guard let author = row.fromUserID, !author.isEmpty else {
            // Строка без автора — служебная (граница сессии, системная метка).
            return .system
        }
        return roleMemberIDs.contains(author) ? .assistant : .user
    }

    private static func origin(for role: MessageRoleV1) -> MessageOriginV1 {
        switch role {
        case .user: return MessageOriginV1(kind: .owner, runID: nil, inputMessageID: nil)
        case .assistant: return MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil)
        case .tool: return MessageOriginV1(kind: .tool, runID: nil, inputMessageID: nil)
        case .system: return MessageOriginV1(kind: .internal, runID: nil, inputMessageID: nil)
        }
    }

    /// Блоки сохранённой строки: её текст одним Markdown-блоком. Готовой
    /// раскладки здесь не появляется — `blocks` прежней строки остаются
    /// серверными данными других потребителей.
    private static func blocks(of row: StoredRow) -> [MessageBlockV1] {
        let content = row.text ?? ""
        guard !content.isEmpty else { return [] }
        return [
            MessageBlockV1(
                blockID: "\(row.id):text:0",
                type: "text",
                revision: 1,
                status: .complete,
                format: "markdown",
                content: content
            )
        ]
    }
}
