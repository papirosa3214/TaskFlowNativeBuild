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

    /// Снимок одного сообщения из истории — для восстановления живого ответа,
    /// у которого сломалась нумерация (`ARCHITECTURE-v1.md` §4). Отдельного
    /// запроса «сообщение по ID» у сервера нет: читаем ту же страницу истории
    /// и ищем в ней. Не нашли — `nil`, это честный ответ, а не пустой снимок.
    static func snapshot(
        messageID: String,
        chatID: String,
        roleMemberIDs: Set<String>,
        api: APIClient
    ) async throws -> ChatMessageV1? {
        try await snapshot(
            messageID: messageID,
            chatID: chatID,
            roleMemberIDs: roleMemberIDs,
            pageData: { try await api.roleChatMessagesPage(id: chatID, limit: pageSize).data }
        )
    }

    /// Тот же поиск по уже полученному телу ответа: разбор один и тот же
    /// (`messages(from:)`), поэтому снимок не обрастает своим чтением.
    static func snapshot(
        messageID: String,
        chatID: String,
        roleMemberIDs: Set<String>,
        pageData: () async throws -> Data
    ) async throws -> ChatMessageV1? {
        let data = try await pageData()
        return try messages(from: data, chatID: chatID, roleMemberIDs: roleMemberIDs)
            .last { $0.messageID == messageID }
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
        /// Позиция события сообщения (`event_seq`) — если строка её несёт:
        /// у прежней истории журнала событий нет, и ключа в ней тоже нет.
        let eventSeq: Int?
        /// Причина остановки ответа (`owner_interrupt`, `limit`, `error`,
        /// `budget_exhausted`).
        let stopReason: String?
        /// Ответ сохранён частично: строка оборвана, даже если причины
        /// остановки в ней нет.
        let partial: Bool?

        enum CodingKeys: String, CodingKey {
            case id
            case chatID = "chat_id"
            case fromUserID = "from_user_id"
            case text
            case kind
            case eventSeq = "event_seq"
            case stopReason = "stop_reason"
            case partial
        }
    }

    // MARK: - Нормализация

    /// Одна сохранённая строка → одно сообщение v1, уже готовое к показу:
    /// блоки полные, статус терминальный.
    private static func message(from row: StoredRow, chatID: String, roleMemberIDs: Set<String>) -> ChatMessageV1 {
        let role = role(of: row, roleMemberIDs: roleMemberIDs)
        return ChatMessageV1(
            schemaVersion: 1,
            conversationID: row.chatID ?? chatID,
            messageID: row.id,
            revision: 1,
            eventSeq: eventSeq(of: row),
            role: role,
            status: status(of: row),
            origin: origin(for: role),
            blocks: blocks(of: row),
            partial: row.partial == true
        )
    }

    /// Позиция события. Нумерация чата (`sequence` = rowid строки) не имеет
    /// к `event_seq` никакого отношения, а своей позиции у сохранённой строки
    /// прежней формы нет — сервер проецирует её с `event_seq: 0`
    /// (`server/src/lib/chatV1/projectLegacyMessage.ts`). Это адаптер старой
    /// истории: журнал начинается заново с живыми событиями, а не с догадки.
    private static func eventSeq(of row: StoredRow) -> Int {
        max(row.eventSeq ?? 0, 0)
    }

    /// Статус сохранённого ответа из причины остановки хода. Сервер пишет
    /// `owner_interrupt` / `limit` / `error` / `budget_exhausted`
    /// (`chatRunStopReason`).
    ///
    /// Остановка — не сбой: `owner_interrupt`, `budget_exhausted` и `limit`
    /// дают `.cancelled` (ход остановлен владельцем, бюджетом или пределом
    /// длины), `error` и неизвестная причина — `.error`. Прежний путь
    /// (`ChatMessageInterruption`) давал для `limit` «Ответ прерван», без
    /// слова «ошибкой» — здесь тот же смысл.
    ///
    /// `partial` без причины — тоже прерывание, а не дописанный ответ: так
    /// же считает прежний путь (`ChatMessageInterruption`, `init?(stopReason:
    /// partial:)`). Поэтому пустой `stop_reason` сам по себе ещё не значит
    /// `.complete`.
    private static func status(of row: StoredRow) -> MessageStatusV1 {
        let reason = (row.stopReason ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if reason.isEmpty { return row.partial == true ? .cancelled : .complete }
        switch reason {
        case "owner_interrupt", "budget_exhausted", "limit": return .cancelled
        default: return .error
        }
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
    /// серверными данными других потребителей: текст побеждает, потому что он
    /// и есть сохранённый ответ.
    ///
    /// Пустой текст блока не даёт: пустая строка не пузырь, а служебное
    /// место (`service_turn`, метка границы сессии) — рисовать его в ленте
    /// значит показывать догадку о содержимом.
    private static func blocks(of row: StoredRow) -> [MessageBlockV1] {
        let content = row.text ?? ""
        guard !content.isEmpty else { return [] }
        return [
            MessageBlockV1(
                blockID: "\(row.id):text:0",
                revision: 1,
                // Сохранённый текст уже не растёт: курсора набора нет даже у
                // ответа, прерванного на полуслове. Оборванность видна статусом
                // сообщения.
                status: .complete,
                text: content
            )
        ]
    }
}
