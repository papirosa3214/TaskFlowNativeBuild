import Foundation
import NewChatCore

/// Загрузка сохранённой истории чата в канонический вид v1.
///
/// Сервер отдаёт историю полями прежней формы (`id`, `text`, …) **и**
/// `blocks_v1` — готовыми блоками v1 (`server/src/lib/chatMessages.ts:250`
/// отдаёт их всегда). Это ЧТЕНИЕ уже сохранённых строк: адаптер один раз
/// переводит их в `ChatMessageV1`, чтобы экран имел один формат сообщения —
/// v1. Блоки берутся только из `blocks_v1` и разбираются настоящим декодером
/// ядра (`MessageBlockV1(json:)`): тип, порядок, ID и нагрузка сохраняются.
/// Сырой `text` строки и прежние серверные `blocks` запасным путём не
/// становятся — иначе на телефоне появилась бы вторая раскладка. Обратно на
/// сервер ничего не уходит, второго формата на запись нет.
enum ChatV1HistoryLoading {
    /// Сколько сохранённых сообщений просим за один раз. Это же значение —
    /// окно ленты (`LocalStore.v1MessageWindow`): всё, что страница положила
    /// в базу, экран видит сразу, без «потерянной истории».
    static let pageSize = LocalStore.v1MessageWindow

    /// Хвост истории — для одной строки, которая только что сохранена сервером
    /// (конец хода роли, пришедший `chat:new`). Читать ради неё всё окно
    /// значит греть телефон на каждом ответе.
    static let savedTailSize = 20

    /// Сколько истории просить, чтобы закрыть снимок или отвеченный вопрос.
    /// Живой ход в базе ещё нет: полное окно (200 строк с `blocks_v1`) —
    /// не размер запроса к модели и не должно блокировать показ шагов.
    static func recoveryPageLimit(needsSnapshot: Bool, isStreaming: Bool) -> Int {
        needsSnapshot && !isStreaming ? pageSize : savedTailSize
    }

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
        // A new connection can supersede an in-flight recovery; do not write
        // its older history after the active snapshot has already been restored.
        try Task.checkCancellation()
        try store.upsertMessages(chatID: chatID, payload: page.data)
        // Признак «окно кончилось» включает догон новее курсора
        // (`SyncEngine.syncMessages`). Старая комната ставит его так же — без
        // него сохранённая строка закрывшегося хода не доезжает до базы, пока
        // чат не откроют заново.
        if page.hasMore != nil { store.setSyncState(SyncStateKeys.chatsPaging, "1") }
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
    ///
    /// Отсутствие `blocks_v1`, `null` вместо него, не массив или невалидный
    /// известный блок — ошибка разбора, а не повод взять `text` строки.
    static func messages(from data: Data, chatID: String, roleMemberIDs: Set<String>) throws -> [ChatMessageV1] {
        let envelope: Envelope
        do {
            envelope = try JSONDecoder().decode(Envelope.self, from: data)
        } catch let error as DecodingError {
            throw StoredRowParseError(error)
        }
        return try envelope.messages.map { row in
            try message(from: row, chatID: chatID, roleMemberIDs: roleMemberIDs)
        }
    }

    /// Одна сохранённая строка из базы → сообщение v1.
    ///
    /// Это вход ленты: в таблице `message` лежит тело строки ровно в том виде,
    /// в каком его отдал сервер (`LocalStore`), — поэтому разбор идёт тем же
    /// адаптером, что и страница истории, а не вторым чтением формата.
    /// `nil` — тело не строка сообщения или блоки нарушают контракт (дефект
    /// записи, а не штатный случай).
    static func message(
        fromStoredPayload data: Data,
        chatID: String,
        roleMemberIDs: Set<String>
    ) -> ChatMessageV1? {
        guard let row = try? JSONDecoder().decode(StoredRow.self, from: data),
              let message = try? message(from: row, chatID: chatID, roleMemberIDs: roleMemberIDs)
        else { return nil }
        return message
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

    /// Строка только что закрывшегося хода — из хвоста истории, а не из всего
    /// окна. Тем же путём, что `savedRow`: поиск по `id`, без второго разбора
    /// тела и без сборки строки на телефоне.
    static func savedTailRow(
        messageID: String,
        chatID: String,
        api: APIClient
    ) async throws -> Data? {
        try await savedRow(messageID: messageID, chatID: chatID, api: api, pageData: {
            try await api.roleChatMessagesPage(id: chatID, limit: savedTailSize).data
        })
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

    /// Ошибка разбора сохранённой строки. Тело не строка сообщения или блоки
    /// не соответствуют контракту (§3 `ARCHITECTURE-v1.md`): такое сообщение
    /// в ленту не идёт — догадка вместо него была бы вторым путём отрисовки.
    enum StoredRowParseError: Error, Equatable {
        /// Тело ответа — не объект с массивом `messages`.
        case notAnEnvelope
        /// Элемент `messages` — не строка сообщения (нет `id`).
        case notARow
        /// Поле строки есть, но неверного типа (`stop_reason: 1`):
        /// типизированное чтение не выдаёт его за «поля нет».
        case fieldInvalid(String)
        /// Ключа `blocks_v1` в строке нет.
        case blocksV1Missing
        /// `blocks_v1` — не массив (`null`, объект, строка).
        case blocksV1NotArray
        /// Блок не прошёл декодер ядра: невалидный известный блок.
        case blockRejected(index: Int)

        /// Ошибка `JSONDecoder` → ошибка разбора строки. Путь кодирования сам
        /// говорит, где сломалось: до `messages` — конверт, элемент массива —
        /// не строка, поле с именем — неверный тип поля.
        init(_ error: DecodingError) {
            let context: DecodingError.Context
            switch error {
            case .keyNotFound(_, let value), .typeMismatch(_, let value),
                 .valueNotFound(_, let value), .dataCorrupted(let value):
                context = value
            }
            let path = context.codingPath
            guard path.count > 1, path.first?.stringValue == "messages" else {
                self = .notAnEnvelope
                return
            }
            guard let last = path.last, last.intValue == nil else {
                self = .notARow
                return
            }
            self = .fieldInvalid(last.stringValue)
        }
    }

    private struct Envelope: Decodable {
        let messages: [StoredRow]
    }

    /// Поля сохранённой строки, которые нужны сообщению v1, и сырое значение
    /// `blocks_v1` для декодера ядра. Остальное (вложения, шаги, вопросы)
    /// вернут отдельные шаги работы, не этот файл.
    ///
    /// Чтение типизированное (`Decodable`): поле, которое есть в строке, но
    /// неверного типа, — ошибка разбора, а не «поля нет». Прежние
    /// optional-поля по-прежнему допускают `null`.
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
        /// Серверные блоки v1 как есть (`blocks_v1`). Отсутствие ключа и
        /// `null` различимы: `nil` — ключа нет, `.null` — ключ есть с `null`.
        let blocksV1: NewChatCore.JSONValue?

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
            case blocksV1 = "blocks_v1"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            // Пустой `id` — не строка сообщения: у неё нет адреса.
            guard !id.isEmpty else {
                throw DecodingError.dataCorruptedError(
                    forKey: .id,
                    in: container,
                    debugDescription: "Пустой id строки сообщения"
                )
            }
            chatID = try container.decodeIfPresent(String.self, forKey: .chatID)
            fromUserID = try container.decodeIfPresent(String.self, forKey: .fromUserID)
            text = try container.decodeIfPresent(String.self, forKey: .text)
            kind = try container.decodeIfPresent(String.self, forKey: .kind)
            eventSeq = try container.decodeIfPresent(Int.self, forKey: .eventSeq)
            stopReason = try container.decodeIfPresent(String.self, forKey: .stopReason)
            partial = try container.decodeIfPresent(Bool.self, forKey: .partial)
            // Чек-листы разбирает та же модель приложения: своего чтения полей
            // здесь не появляется.
            checklistState = try container.decodeIfPresent(
                [ChecklistItemState].self,
                forKey: .checklistState
            )
            // `decodeIfPresent` не различил бы отсутствие ключа и `null`, а
            // сообщению это различие нужно: `nil` — блока нет, `.null` — ошибка.
            if container.contains(.blocksV1) {
                blocksV1 = try container.decode(BlocksV1.self, forKey: .blocksV1).value
            } else {
                blocksV1 = nil
            }
        }
    }

    /// Сырое значение `blocks_v1` в типе ядра (`NewChatCore.JSONValue`).
    ///
    /// Тип ядра не `Decodable`: у него свой разбор на явном стеке ради
    /// глубоких сессий (`Packages/NewChatCore/Sources/NewChatCore/JSONValue.swift`).
    /// Поэтому дерево собирает этот маленький декодер — значения
    /// `singleValueContainer` переводим в `NewChatCore.JSONValue`; своего
    /// парсера JSON здесь нет. Тип приложения `JSONValue` не используется: в
    /// файлах приложения он перекрывает одноимённый тип ядра, и значения молча
    /// теряют типы.
    private struct BlocksV1: Decodable {
        let value: NewChatCore.JSONValue

        init(from decoder: Decoder) throws {
            value = try BlocksV1.value(from: decoder)
        }

        private static func value(from decoder: Decoder) throws -> NewChatCore.JSONValue {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() { return .null }
            // `JSONDecoder` различает строку, число и булево строго: `true` не
            // читается как `1`, а `1` — как `true`.
            if let text = try? container.decode(String.self) { return .string(text) }
            if let flag = try? container.decode(Bool.self) { return .bool(flag) }
            if let object = try? container.decode([String: BlocksV1].self) {
                return .object(object.mapValues(\.value))
            }
            if let array = try? container.decode([BlocksV1].self) { return .array(array.map(\.value)) }
            if let number = try? container.decode(Double.self) { return .number(number) }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Неподдерживаемый JSON-узел"
            )
        }
    }

    // MARK: - Нормализация

    /// Одна сохранённая строка → одно сообщение v1, уже готовое к показу:
    /// блоки полные, статус терминальный.
    private static func message(
        from row: StoredRow,
        chatID: String,
        roleMemberIDs: Set<String>
    ) throws -> ChatMessageV1 {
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
            blocks: try blocks(of: row),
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

    /// Блоки сохранённой строки — только серверные `blocks_v1`, настоящим
    /// декодером ядра. Тип, порядок, `block_id`, ревизия, статус и нагрузка
    /// сохраняются как есть; незнакомый тип ядро принимает и прячет
    /// существующий рендерер.
    ///
    /// Сырой `text` строки и прежние `blocks` не запасной путь: второго
    /// разбора тела на телефоне нет (§5 `ARCHITECTURE-v1.md`). Поэтому
    /// отсутствующий ключ, `null` вместо массива и невалидный известный блок —
    /// ошибка разбора. Пустой массив — корректное пустое сообщение.
    private static func blocks(of row: StoredRow) throws -> [MessageBlockV1] {
        guard let raw = row.blocksV1 else { throw StoredRowParseError.blocksV1Missing }
        guard let items = raw.arrayValue else { throw StoredRowParseError.blocksV1NotArray }
        return try items.enumerated().map { index, item in
            guard let block = MessageBlockV1(json: item) else {
                throw StoredRowParseError.blockRejected(index: index)
            }
            return block
        }
    }
}
