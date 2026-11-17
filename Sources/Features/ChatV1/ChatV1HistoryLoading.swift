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
    /// Сколько сохранённых сообщений просим за один раз. Это же значение —
    /// окно ленты (`LocalStore.v1MessageWindow`): всё, что страница положила
    /// в базу, экран видит сразу, без «потерянной истории».
    static let pageSize = LocalStore.v1MessageWindow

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

    /// Загрузить историю и ЗАПИСАТЬ её в базу — один шаг для экрана.
    ///
    /// Экран больше не получает строк из сети (17.11.2026, `ARCHITECTURE-v1.md`
    /// §4.1): лента читается только из базы. Поэтому история пишется тем же
    /// путём, что и синхронизация — `LocalStore.upsertMessages`, — а не вторым
    /// upsert'ом и не своим разбором тела. Побочный и нужный эффект: строка
    /// истории закрывает черновик живого ответа с тем же `id` в той же
    /// транзакции.
    ///
    /// Возвращает признак сервера «старше окна ещё есть» (`has_more`):
    /// страница 200 строк не может быть всей историей длинного чата, и
    /// догрузка вверх начинается с этого ответа, а не с догадки.
    @discardableResult
    static func loadAndSave(
        chatID: String,
        api: APIClient,
        store: LocalStore
    ) async throws -> Bool? {
        let page = try await api.roleChatMessagesPage(id: chatID, limit: pageSize)
        try store.upsertMessages(chatID: chatID, payload: page.data)
        return page.hasMore
    }

    /// Страница истории СТАРШЕ курсора (`?before=`) — когда в базе под
    /// показанным строк нет, а сервер говорит, что они есть.
    ///
    /// Курсор — `sequence` самой старой показанной строки: сервер считает
    /// `before` по тому же номеру (`rowid`), который база кладёт в `sequence`
    /// (`server/src/routes/chats.ts:1096-1105`). Страница пишется в базу тем же
    /// путём, что и первая (`ChatV1OlderPage.save` → `upsertMessages`), и
    /// показывается наблюдением, а не напрямую.
    @discardableResult
    static func loadOlderAndSave(
        chatID: String,
        before cursor: Int,
        api: APIClient,
        store: LocalStore
    ) async throws -> ChatV1OlderPage.Facts {
        let page = try await api.roleChatMessagesPage(id: chatID, before: cursor, limit: pageSize)
        return try ChatV1OlderPage.save(
            page: page.data,
            hasMore: page.hasMore,
            chatID: chatID,
            store: store
        )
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

    /// Одна сохранённая строка из базы → сообщение v1.
    ///
    /// Это вход ленты: в таблице `message` лежит тело строки ровно в том виде,
    /// в каком его отдал сервер (`LocalStore`), — поэтому разбор идёт тем же
    /// адаптером, что и страница истории, а не вторым чтением формата.
    /// `nil` — тело не строка сообщения (дефект записи, а не штатный случай).
    static func message(
        fromStoredPayload data: Data,
        chatID: String,
        roleMemberIDs: Set<String>
    ) -> ChatMessageV1? {
        guard let row = try? JSONDecoder().decode(StoredRow.self, from: data) else { return nil }
        return message(from: row, chatID: chatID, roleMemberIDs: roleMemberIDs)
    }

    /// Сырая сохранённая строка по `message_id` — тем же телом, каким её пишет
    /// база (`LocalStore.commitSaved`). Так выглядит снимок для перехода
    /// черновика в сохранённую строку: экран отдаёт в базу ровно то, что
    /// пришло с сервера.
    static func savedRow(
        messageID: String,
        chatID: String,
        api: APIClient,
        pageData: (() async throws -> Data)? = nil
    ) async throws -> Data? {
        let data = try await (pageData ?? { try await api.roleChatMessagesPage(id: chatID, limit: pageSize).data })()
        return rawRow(messageID: messageID, pageData: data)
    }

    /// Отметки чек-листов сохранённой строки — тем же телом, каким её пишет
    /// база. Пусто: у строки нет чек-листа, ключа нет или тело не разобралось
    /// (разбор сообщения об этом скажет сам).
    static func checklistState(fromStoredPayload data: Data) -> [ChecklistItemState] {
        guard let row = try? JSONDecoder().decode(StoredRow.self, from: data) else { return [] }
        return row.checklistState ?? []
    }

    /// Найти строку в теле страницы истории без разбора в `ChatMessageV1`.
    static func rawRow(messageID: String, pageData: Data) -> Data? {
        guard let root = try? JSONSerialization.jsonObject(with: pageData) as? [String: Any],
              let rows = root["messages"] as? [Any]
        else { return nil }
        for element in rows {
            guard let object = element as? [String: Any],
                  object["id"] as? String == messageID
            else { continue }
            return try? JSONSerialization.data(withJSONObject: object)
        }
        return nil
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
        /// Отметки чек-листов этого сообщения (`checklist_state`): сервер
        /// кладёт их в каждую строку истории (`server/src/lib/chatMessages.ts`).
        /// Нет ключа — виджетов-чек-листов у сообщения нет.
        let checklistState: [ChecklistItemState]?

        enum CodingKeys: String, CodingKey {
            case id
            case chatID = "chat_id"
            case fromUserID = "from_user_id"
            case text
            case kind
            case eventSeq = "event_seq"
            case stopReason = "stop_reason"
            case partial
            case checklistState = "checklist_state"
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
