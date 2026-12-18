import Foundation

private struct RoleChatsEnvelope: Decodable { let chats: [RoleChat] }
private struct RoleChatEnvelope: Decodable { let chat: RoleChat }
private struct RoleChatMessagesEnvelope: Decodable { let messages: [RoleChatMessage] }
private struct RoleChatMessageEnvelope: Decodable { let message: RoleChatMessage }
private struct RoleChatLiveEnvelope: Decodable { let turns: [RoleChatLiveTurn] }

/// Снимок живых ходов: для отрисовки и, у сервера с дельтами, состояние, с
/// которого продолжают `chats:live:patch` (turn_id, seq).
struct RoleChatLiveSnapshot: Decodable {
    let turns: [RoleChatLiveTurn]
    let states: [RoleChatLiveTurnState]

    private struct MaybeState: Decodable {
        let state: RoleChatLiveTurnState?
        init(from decoder: Decoder) throws { state = try? RoleChatLiveTurnState(from: decoder) }
    }
    private enum CodingKeys: String, CodingKey { case turns }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        turns = try c.decode([RoleChatLiveTurn].self, forKey: .turns)
        // Старый сервер без turn_id — состояний нет, работаем по снимкам.
        states = ((try? c.decode([MaybeState].self, forKey: .turns)) ?? []).compactMap(\.state)
    }
}

private struct RoleChatChecklistEnvelope: Decodable { let checklist_state: [ChecklistItemState] }

private struct CreateRoleChatBody: Encodable {
    let title: String?
    let kind: String
    let member_ids: [String]
    /// Привязка к задаче: чат появляется в её переписке (сервер принимает
    /// `task_id` в `POST /api/chats`).
    let task_id: String?
}

public extension APIClient {
    func projectChat(projectID: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(.post, "/projects/\(projectID)/chat", body: [String: String]())
        return response.chat
    }
    func taskTopic(taskID: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(.post, "/tasks/\(taskID)/topic", body: [String: String]())
        return response.chat
    }
    /// «Продолжить» под планом решения: заблокированный слот идёт дальше.
    func continueSlot(chatID: String, messageID: String) async throws {
        let _: APIOkResponse = try await request(.post, "/threads/\(chatID)/messages/\(messageID)/continue-slot")
    }
    func roleChats(includeClosed: Bool = false) async throws -> [RoleChat] {
        let query = includeClosed ? [URLQueryItem(name: "include_closed", value: "1")] : []
        let response: RoleChatsEnvelope = try await request(.get, "/threads", query: query)
        return response.chats
    }

    /// Постоянная личная комната роли — `POST /api/chats/with-role`; для
    /// внешнего агента создаёт её по просьбе владельца.
    func personalRoom(roleID: String) async throws -> RoleChat {
        struct Body: Encodable { let role_id: String }
        let response: RoleChatEnvelope = try await request(.post, "/threads/with-role", body: Body(role_id: roleID))
        return response.chat
    }

    /// Панель «Комнаты» — `GET /api/chats/rooms` (21.10.2026).
    func chatRooms() async throws -> ChatRoomsSnapshot {
        try await request(.get, "/threads/rooms")
    }

    /// Закрыть или вернуть сессию; постоянные комнаты сервер не закрывает.
    func closeRoleChat(id: String, closed: Bool) async throws -> RoleChat {
        struct Body: Encodable { let closed: Bool }
        let response: RoleChatEnvelope = try await request(.post, "/threads/\(id)/close", body: Body(closed: closed))
        return response.chat
    }

    /// «В архив» (владелец 08.11.2026): чат уходит из списка, история остаётся.
    func archiveRoleChat(id: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(.post, "/threads/\(id)/archive", body: [String: String]())
        return response.chat
    }

    /// Поиск по всем чатам: название, участник, текст переписки.
    func chatSearch(query: String, limit: Int = 30) async throws -> [ChatSearchHit] {
        let items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        let response: ChatSearchEnvelope = try await request(.get, "/threads/search", query: items)
        return response.results
    }

    /// Вернуть из архива: `POST /chats/{id}/unarchive`.
    ///
    /// Тело ответа отдаём как есть: `RoleChat` только разбирается (`Decodable`),
    /// собрать его обратно нельзя, а кешу нужна именно модель сервера —
    /// `LocalStore.restoreChat` кладёт её в строку чата целиком.
    func unarchiveRoleChatBody(id: String) async throws -> Data {
        let (data, _) = try await requestRaw(.post, "/threads/\(id)/unarchive", body: [String: String]())
        return data
    }

    /// «Удалить насовсем»: откатить нельзя, подтверждение — на клиенте.
    @discardableResult
    func purgeRoleChat(id: String) async throws -> APIOkResponse {
        let response: APIOkResponse = try await request(.post, "/threads/\(id)/purge", body: [String: String]())
        try? LocalStore.shared.removePurgedChat(id: id)
        return response
    }

    /// Отправка значения одноразового секретного ввода. Значение уходит
    /// только на отдельный маршрут `/secret-inputs` и не попадает в текст
    /// сообщения; сервер отдаёт короткий итог без значения.
    internal func pendingSecretInputs(chatID: String) async throws -> [PendingSecretInput] {
        struct Envelope: Decodable { let requests: [PendingSecretInput] }
        let result: Envelope = try await request(.get, "/threads/\(chatID)/secret-inputs", caching: false)
        return result.requests
    }

    /// Разбор ответа сервера по действию интеграции. Поля и операции — с
    /// сервера; `error` непустой — сервер отказал, показываем его `message`.
    internal struct IntegrationActionBody: Decodable {
        struct Field: Decodable { let key: String; let label: String; let value: String; let multiline: Bool? }
        struct Operation: Decodable { let id: String; let label: String }
        let id: String
        let title: String
        let state: String
        let revision: Int
        let statusText: String?
        let fields: [Field]
        let operations: [Operation]
        let note: String?
        let error: String?
        let message: String?

        var formState: ActionFormState {
            ActionFormState(
                title: title,
                statusText: statusText ?? (error == nil ? "Готово" : "Не выполнено"),
                note: [message, note].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? "",
                revision: revision,
                fields: fields.map { ActionFormField(key: $0.key, label: $0.label, value: $0.value, multiline: $0.multiline ?? false) },
                operations: operations.map { ActionFormOperation(id: $0.id, label: $0.label) },
                canEdit: state == "ready" && error == nil,
                error: error
            )
        }
    }

    /// Серверное действие интеграции: состояние формы и исполнение
    /// (11.12.2026). Поля и кнопки задаёт сервер — клиент только показывает.
    internal func integrationAction(chatID: String, actionID: String) async throws -> ActionFormState {
        let raw: IntegrationActionBody = try await request(.get, "/threads/\(chatID)/integration-actions/\(actionID)", caching: false)
        return raw.formState
    }

    internal func executeIntegrationAction(chatID: String, actionID: String, requestID: String,
                                           operation: String, revision: Int, fields: [String: String]?) async throws -> ActionFormState {
        struct Command: Encodable { let requestId: String; let operation: String; let revision: Int; let fields: [String: String]? }
        let raw: IntegrationActionBody = try await request(
            .post,
            "/threads/\(chatID)/integration-actions/\(actionID)/execute",
            body: Command(requestId: requestID, operation: operation, revision: revision, fields: fields),
            caching: false
        )
        return raw.formState
    }

    internal func secretInputStatus(chatID: String, requestID: String) async throws -> SecretInputStatus {
        try await request(.get, "/threads/\(chatID)/secret-inputs/\(requestID)", caching: false)
    }
    internal func retrySecretInput(chatID: String, requestID: String) async throws -> SecretInputStatus {
        try await request(.post, "/threads/\(chatID)/secret-inputs/\(requestID)/retry", caching: false)
    }

    internal func submitSecretInput(chatID: String, requestID: String, values: [String: String], confirmed: Bool) async throws -> SecretInputResult {
        struct Body: Encodable { let value: String?; let values: [String: String]?; let confirm_save: Bool }
        struct Result: Decodable { let ok: Bool; let summary: String? }
        let result: Result = try await request(
            .post,
            "/threads/\(chatID)/secret-inputs/\(requestID)/submit",
            body: Body(value: values.count == 1 ? values["value"] : nil, values: values, confirm_save: confirmed),
            timeout: APIClient.defaultTimeout,
            caching: false
        )
        return SecretInputResult(message: result.summary ?? "Значение принято защищённо.")
    }

    func createRoleChat(title: String?, memberIDs: [String], taskID: String? = nil) async throws -> RoleChat {
        let body = CreateRoleChatBody(
            title: title,
            kind: memberIDs.count == 1 ? "direct" : "group",
            member_ids: memberIDs,
            task_id: taskID
        )
        let response: RoleChatEnvelope = try await request(.post, "/threads", body: body)
        return response.chat
    }

    /// Ветка от сообщения: новый чат с теми же участниками и своей сессией роли.
    func createChatBranch(chatID: String, messageID: String, contextMode: String? = nil) async throws -> RoleChat {
        struct Body: Encodable {
            let message_id: String
            let context_mode: String?
        }
        let body = Body(message_id: messageID, context_mode: contextMode)
        let response: RoleChatEnvelope = try await request(.post, "/threads/\(chatID)/branch", body: body)
        return response.chat
    }

    func roleChat(id: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(.get, "/threads/\(id)")
        return response.chat
    }

    /// Проекция истории сообщений.
    ///
    /// `.list` (29.10.2026, «телефон — чисто окошко»): сервер не присылает
    /// вывод инструмента и аргументы вызова в шагах — они весили 3,2 МБ на
    /// 20 чатов, а рисуются только в раскрытой шторке шага. Полные тела
    /// телефон берёт по шагу, когда владелец его раскрывает.
    /// `.full` — прежний полный ответ.
    public enum ChatMessageProjection: String, Sendable {
        case list
        case full
    }

    func roleChatMessages(id: String, projection: ChatMessageProjection = .list) async throws -> [RoleChatMessage] {
        var query: [URLQueryItem] = []
        if projection == .list { query.append(URLQueryItem(name: "projection", value: "list")) }
        let response: RoleChatMessagesEnvelope = try await request(.get, "/threads/\(id)/messages", query: query)
        return response.messages
    }

    /// `GET /api/chats/:chatId/messages/:messageId/steps/:stepId` — тело
    /// одного шага: аргументы вызова и вывод инструмента (29.10.2026).
    ///
    /// В истории эти тела не присылаются: телефон разбирал бы мегабайты,
    /// нужные одному шагу за раз. Владелец раскрыл шаг — телефон спросил
    /// ровно этот шаг.
    func messageStep(chatID: String, messageID: String, stepID: String) async throws -> RoleChatLiveStep {
        struct Envelope: Decodable { let step: RoleChatLiveStep }
        let envelope: Envelope = try await request(.get, "/threads/\(chatID)/messages/\(messageID)/steps/\(stepID)")
        return envelope.step
    }

    /// Прошлые ответы из `ResponseCache` — показать до сети.
    func cachedRoleChats(includeClosed: Bool = false) -> [RoleChat]? {
        let query = includeClosed ? [URLQueryItem(name: "include_closed", value: "1")] : []
        return cached(RoleChatsEnvelope.self, "/threads", query: query)?.chats
    }

    func cachedChatRooms() -> ChatRoomsSnapshot? {
        cached(ChatRoomsSnapshot.self, "/threads/rooms")
    }

    func cachedRoleChatMessages(id: String) -> [RoleChatMessage]? {
        cached(RoleChatMessagesEnvelope.self, "/threads/\(id)/messages",
               query: [URLQueryItem(name: "projection", value: "list")])?.messages
    }

    /// Идущие сейчас ходы ролей в чате — снимок для открывшего чат посреди
    /// ответа или после переподключения; дальше обновления идут `chats:live`.
    func reactToRoleChatMessage(chatID: String, messageID: String, emoji: String?) async throws -> RoleChatMessage {
        struct Body: Encodable {
            let emoji: String?
            enum CodingKeys: String, CodingKey { case emoji }
            func encode(to encoder: Encoder) throws {
                var container = encoder.container(keyedBy: CodingKeys.self)
                if let emoji { try container.encode(emoji, forKey: .emoji) }
                else { try container.encodeNil(forKey: .emoji) }
            }
        }
        let response: RoleChatMessageEnvelope = try await request(.post, "/threads/\(chatID)/messages/\(messageID)/reaction", body: Body(emoji: emoji))
        return response.message
    }

    /// Отметка пункта checklist-виджета — один POST, ровно как у реакции
    /// (карточка 21842242). Сервер проверяет, что такой пункт есть в тексте
    /// сообщения, и отдаёт состояние всего сообщения: перерисовывать по
    /// ответу, отдельный GET не нужен.
    func setRoleChatChecklistItem(chatID: String, messageID: String, item: ChecklistItemState) async throws -> [ChecklistItemState] {
        struct Body: Encodable {
            let widget_key: String
            let item_key: String
            let done: Bool
        }
        let response: RoleChatChecklistEnvelope = try await request(
            .post,
            "/threads/\(chatID)/messages/\(messageID)/checklist",
            body: Body(widget_key: item.widgetKey, item_key: item.itemKey, done: item.done)
        )
        return response.checklist_state
    }

    internal func resumeRoleChatGoal(chatID: String, goalID: String) async throws -> ChatGoal? {
        struct Body: Encodable {
            let text = "Продолжи текущую цель по сохранённому чек-листу с первого незавершённого шага. Сверь уже выполненное и не повторяй его."
            let work_mode = RoleChatWorkMode.work
            let resume_goal_id: String
        }
        let receipt: ChatGoalEnvelope = try await request(.post, "/threads/\(chatID)/messages", body: Body(resume_goal_id: goalID))
        return receipt.goal
    }

    internal func dismissRoleChatGoal(chatID: String, goalID: String) async throws -> ChatGoal? {
        let response: ChatGoalEnvelope = try await request(.delete, "/threads/\(chatID)/goal/\(goalID)")
        return response.goal
    }

    internal func roleChatGoal(id: String) async throws -> ChatGoal? {
        let response: ChatGoalEnvelope = try await request(.get, "/threads/\(id)/goal")
        return response.goal
    }

    func roleChatLive(id: String) async throws -> [RoleChatLiveTurn] {
        let response: RoleChatLiveEnvelope = try await request(.get, "/threads/\(id)/live")
        return response.turns
    }

    internal func roleChatLiveSnapshot(id: String) async throws -> RoleChatLiveSnapshot {
        try await request(.get, "/threads/\(id)/live")
    }

    /// Ответ владельца на уточнение роли (26.10.2026): сервер сохраняет
    /// ответ, кладёт его в чат обычным сообщением и поднимает новый ход роли
    /// — работа продолжается с места остановки. Один POST, как у реакции.
    func answerChatQuestion(chatID: String, questionID: String,
                            answers: [ChatQuestionAnswerEntry],
                            note: String? = nil) async throws -> RoleChatMessage {
        struct Body: Encodable {
            let answers: [ChatQuestionAnswerEntry]
            let note: String?
        }
        let response: RoleChatMessageEnvelope = try await request(
            .post,
            "/threads/\(chatID)/questions/\(questionID)/answer",
            body: Body(answers: answers, note: note)
        )
        return response.message
    }

    /// Ответ по номеру вопроса, без чата (сервер 8ddc9d78, владелец
    /// 13.11.2026): вопрос — запись в таблице, чат лишь место показа.
    func answerQuestion(questionID: String, answers: [ChatQuestionAnswerEntry], note: String? = nil) async throws {
        struct Body: Encodable {
            let answers: [ChatQuestionAnswerEntry]
            let note: String?
        }
        struct Reply: Decodable { let resumed: Bool? }
        let _: Reply = try await request(.post, "/questions/\(questionID)/answer", body: Body(answers: answers, note: note))
    }

    /// `recipientSubtaskID` — шаг плана, которому адресовано сообщение: сервер
    /// доставляет его роли этого шага, а не всем участникам чата.
    func sendRoleChatMessage(chatID: String, text: String, attachmentIDs: [String] = [], mode: RoleChatWorkMode = .work, executionMode: ChatExecutionMode? = nil,
                             model: String? = nil, recipientSubtaskID: String? = nil, replyToMessageID: String? = nil, replaceGoalID: String? = nil, clientSendID: String? = nil, receiveSaved: ((Data) -> Void)? = nil) async throws -> RoleChatMessage {
        struct Body: Encodable { let text: String; let attachment_ids: [String]; let work_mode: RoleChatWorkMode; let execution_mode: ChatExecutionMode?; let model: String?; let recipient_subtask_id: String?; let reply_to_message_id: String?; let replace_goal_id: String? }
        let body = Body(text: text, attachment_ids: attachmentIDs, work_mode: mode, execution_mode: executionMode, model: model, recipient_subtask_id: recipientSubtaskID, reply_to_message_id: replyToMessageID, replace_goal_id: replaceGoalID)
        let headers = clientSendID.map { ["Idempotency-Key": $0] } ?? [:]
        // v1 сохраняет исходный ответ целиком, включая blocks_v1. Остальные
        // вызывающие остаются на прежнем request и прежнем декодере ошибок.
        if let receiveSaved {
            let (data, _) = try await requestRaw(.post, "/threads/\(chatID)/messages", body: body, headers: headers)
            let response = try decode(RoleChatMessageEnvelope.self, from: data)
            receiveSaved(data)
            return response.message
        }
        let response: RoleChatMessageEnvelope = try await request(.post, "/threads/\(chatID)/messages", body: body, headers: headers)
        return response.message
    }

    internal func unlockBuzzRoleChat(_ client: BuzzPrivateChatClient, chatID: String, password: String) async throws -> ContinuousClock.Instant {
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        return try await client.unlock(chatID: chatID, bearer: bearer, password: password)
    }

    internal func discoverBuzzRoleChat(_ client: BuzzPrivateChatClient, password: String, create: Bool = false) async throws
        -> (chat: RoleChat, expires: ContinuousClock.Instant) {
        struct Descriptor: Decodable { let chat: RoleChat }
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        let result = try await client.discoverAndUnlock(bearer: bearer, password: password, create: create)
        return (try decode(Descriptor.self, from: result.data).chat, result.expires)
    }

    internal func sendBuzzRoleChatMessage(_ client: BuzzPrivateChatClient, chatID: String, text: String, clientSendID: String,
                                receiveSaved: ((Data) -> Void)? = nil) async throws -> RoleChatMessage {
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        let data = try await client.send(chatID: chatID, bearer: bearer, text: text, draftID: clientSendID)
        let response = try decode(RoleChatMessageEnvelope.self, from: data)
        receiveSaved?(data)
        return response.message
    }

    internal func buzzRoleChatHistory(_ client: BuzzPrivateChatClient, chatID: String, after: Int? = nil,
                            before: Int? = nil, limit: Int = 50) async throws
        -> (messages: [RoleChatMessage], cursor: Int, hasMore: Bool, data: Data) {
        struct Page: Decodable { let messages: [RoleChatMessage]; let cursor: Int; let has_more: Bool }
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        let data = try await client.history(chatID: chatID, bearer: bearer, after: after, before: before, limit: limit)
        let page = try decode(Page.self, from: data)
        return (page.messages, page.cursor, page.has_more, data)
    }

    internal func buzzRoleChatChanges(_ client: BuzzPrivateChatClient, chatID: String, after: String?) async throws
        -> (cursor: String, changed: Bool) {
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        return try await client.changes(chatID: chatID, bearer: bearer, after: after)
    }

    internal func buzzRoleChatStatus(_ client: BuzzPrivateChatClient, chatID: String) async throws -> ChatComposerStatus {
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        let data = try await client.composerStatus(chatID: chatID, bearer: bearer)
        return try decode(ChatComposerStatus.self, from: data)
    }

    internal func stopBuzzRoleChat(_ client: BuzzPrivateChatClient, chatID: String) async throws -> (stopped: Int, alreadySending: Int) {
        struct Result: Decodable { let stopped: Int; let already_sending: Int? }
        guard let bearer = KeychainService.shared.token else { throw BuzzPrivateError.unlockRequired }
        let data = try await client.stop(chatID: chatID, bearer: bearer)
        let result = try decode(Result.self, from: data)
        return (result.stopped, result.already_sending ?? 0)
    }

    /// Новая сессия без удаления истории (владелец 25.09.2026, docs/ПЛАН
    /// Супер Помощник владельца/): сбрасывает память роли в этом чате, история
    /// остаётся — сервер сам кладёт видимую метку-разделитель.
    func newRoleChatSession(chatID: String, roleID: String) async throws -> RoleChatMessage {
        struct Body: Encodable { let role_id: String }
        let response: RoleChatMessageEnvelope = try await request(
            .post, "/threads/\(chatID)/new-session", body: Body(role_id: roleID)
        )
        return response.message
    }

    /// «Сжать» (владелец 20.10.2026): сжать сессию роли в этом чате. Лента
    /// не меняется; роль продолжит ту же сессию, только короче.
    func compactRoleChatSession(chatID: String, roleID: String) async throws {
        struct Body: Encodable { let role_id: String }
        struct Result: Decodable { let ok: Bool }
        let _: Result = try await request(.post, "/threads/\(chatID)/compact", body: Body(role_id: roleID), timeout: APIClient.aiTimeout)
    }

    /// Остановить идущий ход роли (или всех ролей, если `roleID == nil`).
    /// Написанное ролью до остановки сервер кладёт в чат обычным ответом.
    @discardableResult
    func stopRoleChat(chatID: String, roleID: String? = nil) async throws -> Int {
        try await stopRoleChatWithStatus(chatID: chatID, roleID: roleID).stopped
    }

    internal func stopRoleChatWithStatus(chatID: String, roleID: String? = nil) async throws
        -> (stopped: Int, alreadySending: Int) {
        let body: [String: JSONValue] = roleID.map { ["role_id": .string($0)] } ?? [:]
        struct Result: Decodable {
            let stopped: Int
            let already_sending: Int?
        }
        let response: Result = try await request(.post, "/threads/\(chatID)/stop", body: body)
        return (response.stopped, response.already_sending ?? 0)
    }

    func stopRoleCoordination(chatID: String, messageID: String) async throws {
        struct Result: Decodable { let stopped: Int }
        let _: Result = try await request(.post, "/threads/\(chatID)/coordination/\(messageID)/stop", body: [String: String]())
    }

    /// Записать ход роли как навык (19.11.2026). Сервер отвечает `202 {ok:true}`,
    /// а если навык уже записан или запрошен — `409` (`APIError.conflict`):
    /// что показать, решает строка ленты, разбора здесь нет.
    func saveRoleChatSkill(chatID: String, messageID: String) async throws {
        let _: APIOkResponse = try await request(
            .post, "/threads/\(chatID)/messages/\(messageID)/save-skill", body: [String: String]())
    }

    /// Сервер использует тот же raw-upload, что `/chat/attachments`.
    func uploadRoleChatAttachment(fileName: String, data: Data, mime: String) async throws -> ApiChatAttachment {
        struct Envelope: Decodable { let attachment: ApiChatAttachment }
        let response: Envelope = try await uploadRaw(
            path: "/threads/attachments",
            query: [URLQueryItem(name: "name", value: fileName)],
            data: data,
            mime: mime
        )
        return response.attachment
    }

    func addRoleChatMember(chatID: String, memberID: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(
            .post, "/threads/\(chatID)/members", body: ["member_id": memberID]
        )
        return response.chat
    }

    func removeRoleChatMember(chatID: String, memberID: String) async throws -> RoleChat {
        let response: RoleChatEnvelope = try await request(
            .delete, "/threads/\(chatID)/members/\(memberID)"
        )
        return response.chat
    }

    /// Отметить чат прочитанным (участник). По этой отметке список чатов
    /// считает бейдж непрочитанных (миграция 055); зовётся при открытии
    /// комнаты и когда в открытом чате появилось чужое сообщение.
    func markRoleChatRead(id: String) async throws {
        try await requestVoid(.post, "/threads/\(id)/read")
    }

    /// Удалить сообщения чата. `ids` — выборка из режима выбора в комнате;
    /// пустой список означает «очистить чат целиком» и разрешён только
    /// создателю (владелец 21.09.2026: «либо удалить все, либо выбрать
    /// отдельные сообщения и потом удалить их»).
    @discardableResult
    func deleteRoleChatMessages(chatID: String, ids: [String] = []) async throws -> Int {
        var query: [URLQueryItem] = []
        if !ids.isEmpty {
            query.append(URLQueryItem(name: "ids", value: ids.joined(separator: ",")))
        }
        struct Result: Decodable { let deleted: Int }
        let response: Result = try await request(.delete, "/threads/\(chatID)/messages", query: query)
        return response.deleted
    }

    /// Отозвать своё сообщение до начала исполнения. Сервер атомарно
    /// отменяет очередь; 409 означает, что роль уже взяла сообщение.
    func withdrawRoleChatMessage(chatID: String, messageID: String) async throws {
        try await requestVoid(.post, "/threads/\(chatID)/messages/\(messageID)/withdraw")
    }

    /// Удалить чат целиком (создатель). Сообщения уходят каскадом.
    func deleteRoleChat(id: String) async throws {
        try await requestVoid(.delete, "/threads/\(id)")
    }

    /// Переименовать чат (создатель). Пустая строка снимает название — тогда
    /// список и шапка показывают состав участников.
    func renameRoleChat(id: String, title: String) async throws -> RoleChat {
        let body: [String: JSONValue] = ["title": .string(title)]
        let response: RoleChatEnvelope = try await request(.patch, "/threads/\(id)", body: body)
        return response.chat
    }

    /// Положить сессию в проект-папку или достать (`nil`). Только создатель;
    /// комнаты задач и служебные сервер не перекладывает (владелец 12.11.2026).
    func setRoleChatProject(id: String, projectID: String?) async throws -> RoleChat {
        let body: [String: JSONValue] = ["project_id": projectID.map { .string($0) } ?? .null]
        let response: RoleChatEnvelope = try await request(.patch, "/threads/\(id)", body: body)
        return response.chat
    }

    /// Привязать чат к задаче или отвязать (`nil`). Только создатель чата.
    /// Привязанный чат показывается в ленте задачи, а его сообщения начинают
    /// наследовать её — сервер переносит и уже написанные.
    ///
    /// Тело собирается вручную, а не `Encodable` с опционалом: синтезированный
    /// энкодер ПРОПУСКАЕТ `nil`, и сервер не отличил бы «отвязать» от «поле не
    /// пришло». Здесь `task_id: null` уходит явно.
    func bindRoleChatToTask(id: String, taskID: String?) async throws -> RoleChat {
        let body: [String: JSONValue] = ["task_id": taskID.map { .string($0) } ?? .null]
        let response: RoleChatEnvelope = try await request(.patch, "/threads/\(id)", body: body)
        return response.chat
    }
}

extension APIClient {
    func chatComposerControls(chatID: String, roleID: String) async throws -> ChatComposerControls {
        try await request(.get, "/threads/\(chatID)/controls", query: [URLQueryItem(name: "role_id", value: roleID)])
    }

    func chatContextAssembly(chatID: String, roleID: String) async throws -> ChatContextAssembly {
        try await request(
            .get, "/threads/\(chatID)/context-assembly",
            query: [URLQueryItem(name: "role_id", value: roleID)],
            timeout: 15,
            caching: false)
    }
}

private struct RoleChatDiscussionEnvelope: Decodable { let discussion: RoleChatDiscussion }
private struct RoleChatDiscussionsEnvelope: Decodable { let discussions: [RoleChatDiscussion] }

public extension APIClient {
    // Обсуждение работающей карточки (сервер: миграция 175_task_discussions,
    // карточка 252c400e, этапы 3–4). Обсуждение — отдельная сущность: свой
    // жизненный цикл, свой итог и своё обязательство для исполнителя.

    /// Открыть обсуждение карточки: `POST /api/tasks/:taskId/discussions`.
    /// Открывает владелец карточки.
    func createTaskDiscussion(taskID: String, subtaskID: String, role: String,
                              title: String? = nil) async throws -> RoleChatDiscussion {
        struct Body: Encodable {
            let subtask_id: String
            let role: String
            let title: String?
        }
        let response: RoleChatDiscussionEnvelope = try await request(
            .post, "/tasks/\(taskID)/discussions",
            body: Body(subtask_id: subtaskID, role: role, title: title))
        return response.discussion
    }

    /// Обсуждения карточки: `GET /api/tasks/:taskId/discussions`.
    func taskDiscussions(taskID: String) async throws -> [RoleChatDiscussion] {
        let response: RoleChatDiscussionsEnvelope = try await request(.get, "/tasks/\(taskID)/discussions")
        return response.discussions
    }

    /// Состояние обсуждения: `GET /api/discussions/:id`.
    func taskDiscussion(id: String) async throws -> RoleChatDiscussion {
        let response: RoleChatDiscussionEnvelope = try await request(.get, "/discussions/\(id)")
        return response.discussion
    }

    /// Закрыть обсуждение: сервер собирает итог и обязательство для
    /// исполнителя. Повторный вызов возвращает тот же итог, а не второй.
    func closeTaskDiscussion(id: String, recipientSubtaskID: String? = nil) async throws -> RoleChatDiscussion {
        let body: [String: JSONValue] = ["recipient_subtask_id": recipientSubtaskID.map { .string($0) } ?? .null]
        let response: RoleChatDiscussionEnvelope = try await request(.post, "/discussions/\(id)/close", body: body)
        return response.discussion
    }

    /// Принять обязательство: подтверждение, что итог доставлен исполнителю.
    func acceptTaskDiscussion(id: String) async throws -> RoleChatDiscussion {
        let response: RoleChatDiscussionEnvelope = try await request(.post, "/discussions/\(id)/accept", body: [String: JSONValue]())
        return response.discussion
    }
}


extension APIClient {
    func chatSections() async throws -> [ChatSection] {
        let response: ChatSectionsEnvelope = try await request(.get, "/chat-sections")
        return response.sections
    }

    func saveChatSection(id: String?, name: String, chatIDs: [String]) async throws -> ChatSection {
        let body = ChatSectionUpdate(name: name, chat_ids: chatIDs)
        let response: ChatSectionEnvelope
        if let id { response = try await request(.patch, "/chat-sections/\(id)", body: body) }
        else { response = try await request(.post, "/chat-sections", body: body) }
        return response.section
    }

    func setChatSectionMembership(id: String, chatID: String, included: Bool) async throws -> ChatSection {
        let response: ChatSectionEnvelope = try await request(included ? .put : .delete,
                                                              "/chat-sections/\(id)/chats/\(chatID)")
        return response.section
    }

    func deleteChatSection(id: String) async throws {
        let _: DeleteChatSectionResponse = try await request(.delete, "/chat-sections/\(id)")
    }
}
private struct DeleteChatSectionResponse: Decodable { let ok: Bool }

struct PendingSecretInput: Decodable, Identifiable {
    struct Field: Decodable { let id: String; let label: String }
    let id: String
    let title: String
    let purpose: String
    let fields: [Field]
    let expires_at: String?

    var expiryDate: Date? {
        guard let expires_at else { return nil }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(expires_at)
    }
}

struct SecretInputStatus: Decodable, Sendable {
    let id: String
    let state: String
    let can_retry: Bool
    let requires_save_confirmation: Bool
}
