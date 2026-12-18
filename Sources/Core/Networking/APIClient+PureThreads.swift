import Foundation

private struct PureThreadsEnvelope: Decodable {
    let threads: [PureThread]
}

private struct CreatePureThreadBody: Encodable {
    let title: String
}

private struct StopPureThreadResponse: Decodable {
    let stopped: Int
}

private struct RenamePureThreadBody: Encodable {
    let title: String
}

private struct DeletePureThreadResponse: Decodable {
    let deleted: Bool
}

private struct SendPureThreadMessageBody: Encodable {
    let text: String
    let roleID: String
    let attachmentIDs: [String]

    enum CodingKeys: String, CodingKey {
        case text
        case roleID = "role_id"
        case attachmentIDs = "attachment_ids"
    }
}

private struct PureThreadUploadEnvelope: Decodable {
    let attachment: PureThreadAttachment
}

struct PureThreadResources: Decodable, Sendable {
    let context: ChatContextSnapshot
    let attachments: [ChatThreadResources.Attachment]
    let artifacts: [ChatThreadResources.Artifact]
}

public extension APIClient {
    internal func pureThreadContext(threadID: String, roleID: String) async throws -> ChatContextSnapshot {
        try await request(.get, "/threads/\(threadID)/context?role_id=\(roleID)", caching: false)
    }

    internal func pureThreadResources(threadID: String, roleID: String) async throws -> PureThreadResources {
        try await request(.get, "/threads/\(threadID)/thread-resources?role_id=\(roleID)", caching: false)
    }

    internal func pureThreadContextAssembly(threadID: String, roleID: String) async throws -> ChatContextAssembly {
        try await request(.get, "/threads/\(threadID)/context-assembly?role_id=\(roleID)", caching: false)
    }

    /// Рабочая папка текущей сессии треда.
    func pureThreadFiles(threadID: String, roleID: String, path: String) async throws -> ChatThreadFileList {
        try await request(.get, "/threads/\(threadID)/files", query: [
            URLQueryItem(name: "role_id", value: roleID), URLQueryItem(name: "path", value: path)
        ], caching: false)
    }

    internal func pureThreadFileText(threadID: String, roleID: String, path: String) async throws -> ChatFileText {
        try await request(.get, "/threads/\(threadID)/files", query: [
            URLQueryItem(name: "role_id", value: roleID), URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "text", value: "1")
        ], caching: false)
    }

    func setPureThreadChecklistItem(threadID: String, messageID: String, item: ChecklistItemState) async throws -> [ChecklistItemState] {
        struct Body: Encodable { let widget_key: String; let item_key: String; let done: Bool }
        struct Reply: Decodable { let checklist_state: [ChecklistItemState] }
        let reply: Reply = try await request(.post, "/threads/\(threadID)/messages/\(messageID)/checklist",
            body: Body(widget_key: item.widgetKey, item_key: item.itemKey, done: item.done))
        return reply.checklist_state
    }

    internal func pureThreadActionFormEndpoint(threadID: String) -> ActionFormEndpoint {
        struct Command: Encodable { let requestId: String; let operation: String; let revision: Int; let fields: [String: String]? }
        return ActionFormEndpoint(load: { actionID in
            let raw: IntegrationActionBody = try await self.request(.get,
                "/threads/\(threadID)/integration-actions/\(actionID)", caching: false)
            return raw.formState
        }, execute: { actionID, requestID, operation, revision, fields in
            let raw: IntegrationActionBody = try await self.request(.post,
                "/threads/\(threadID)/integration-actions/\(actionID)/execute",
                body: Command(requestId: requestID, operation: operation, revision: revision, fields: fields), caching: false)
            return raw.formState
        })
    }

    /// Каталог чистых тредов текущего владельца, newest first.
    func pureThreads() async throws -> [PureThread] {
        let response: PureThreadsEnvelope = try await request(.get, "/threads", caching: false)
        return response.threads
    }

    /// Создать чистый тред. Название необязательно — сервер подставит своё.
    func createPureThread(title: String? = nil) async throws -> PureThread {
        let trimmed = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return try await request(.post, "/threads", body: CreatePureThreadBody(title: trimmed))
    }

    /// История треда. Без курсора сервер отдаёт всю историю; `before` —
    /// догрузка старше, `after` — новее, `limit` — размер страницы (1...200).
    func pureThreadMessages(
        threadID: String,
        before: Int? = nil,
        after: Int? = nil,
        limit: Int? = nil,
        delegated: Bool = false
    ) async throws -> PureThreadMessagesPage {
        var query: [URLQueryItem] = []
        if let before { query.append(URLQueryItem(name: "before", value: String(before))) }
        if let after { query.append(URLQueryItem(name: "after", value: String(after))) }
        if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        if delegated { query.append(URLQueryItem(name: "history", value: "delegated")) }
        return try await request(.get, "/threads/\(threadID)/messages", query: query, caching: !delegated)
    }


    /// Одноразовый секретный ввод в чистом треде. Значение уходит только на
    /// отдельный no-store маршрут и не попадает в сообщения.
    internal func pureThreadComposerQuestion(threadID: String) async throws -> ChatV1ComposerQuestion.Snapshot {
        try await request(.get, "/threads/\(threadID)/composer-question", caching: false)
    }

    func answerPureThreadQuestion(
        threadID: String, questionID: String, answers: [ChatQuestionAnswerEntry], note: String?
    ) async throws {
        struct Body: Encodable {
            let answers: [ChatQuestionAnswerEntry]
            let note: String?
        }
        struct Reply: Decodable { let resumed: Bool }
        let _: Reply = try await request(
            .post, "/threads/\(threadID)/questions/\(questionID)/answer",
            body: Body(answers: answers, note: note), caching: false
        )
    }

    internal func pendingPureThreadSecrets(threadID: String) async throws -> [PendingSecretInput] {
        struct Envelope: Decodable { let requests: [PendingSecretInput] }
        let result: Envelope = try await request(.get, "/threads/\(threadID)/secret-inputs", caching: false)
        return result.requests
    }

    internal func pureThreadSecretStatus(threadID: String, requestID: String) async throws -> SecretInputStatus {
        try await request(.get, "/threads/\(threadID)/secret-inputs/\(requestID)", caching: false)
    }

    internal func retryPureThreadSecret(threadID: String, requestID: String) async throws -> SecretInputStatus {
        try await request(.post, "/threads/\(threadID)/secret-inputs/\(requestID)/retry", caching: false)
    }

    internal func submitPureThreadSecret(
        threadID: String,
        requestID: String,
        values: [String: String],
        confirmed: Bool
    ) async throws -> SecretInputResult {
        struct Body: Encodable { let value: String?; let values: [String: String]?; let confirm_save: Bool }
        struct Result: Decodable { let ok: Bool; let summary: String? }
        let result: Result = try await request(
            .post,
            "/threads/\(threadID)/secret-inputs/\(requestID)/submit",
            body: Body(value: values.count == 1 ? values["value"] : nil, values: values, confirm_save: confirmed),
            timeout: Self.defaultTimeout,
            caching: false
        )
        return SecretInputResult(message: result.summary ?? "Значение принято защищённо.")
    }

    /// Переименовать чистый тред.
    func renamePureThread(threadID: String, title: String) async throws -> PureThread {
        try await request(.patch, "/threads/\(threadID)", body: RenamePureThreadBody(title: title))
    }

    /// Удалить чистый тред вместе с его историей.
    func deletePureThread(threadID: String) async throws {
        let _: DeletePureThreadResponse = try await request(.delete, "/threads/\(threadID)")
    }

    /// Остановить активный ход чистого треда через действующий runtime.
    func startNewPureThreadSession(threadID: String) async throws -> Int {
        struct Reply: Decodable {
            let historyStartSequence: Int
            enum CodingKeys: String, CodingKey { case historyStartSequence = "history_start_seq" }
        }
        let response: Reply = try await request(.post, "/threads/\(threadID)/new-session", body: PureThreadEmptyBody())
        return response.historyStartSequence
    }

    func compactPureThreadSession(threadID: String, roleID: String) async throws {
        let _: APIOkResponse = try await request(.post, "/threads/\(threadID)/compact", body: ["role_id": roleID])
    }

    func stopPureThread(threadID: String) async throws -> Int {
        let response: StopPureThreadResponse = try await request(.post, "/threads/\(threadID)/stop", body: PureThreadEmptyBody())
        return response.stopped
    }

    /// Отправить сообщение в чистый тред и дождаться ответа агента.
    /// `idempotencyKey` обязателен сервером: повтор с тем же ключом не
    /// запускает второй ход и возвращает сохранённый результат.
    func uploadPureThreadAttachment(fileName: String, data: Data, mime: String) async throws -> PureThreadAttachment {
        let response: PureThreadUploadEnvelope = try await uploadRaw(
            path: "/chats/attachments",
            query: [URLQueryItem(name: "name", value: fileName)],
            data: data,
            mime: mime
        )
        return response.attachment
    }

    func downloadPureThreadAttachment(id: String) async throws -> Data {
        try await downloadAttachment(id: id)
    }

    func sendPureThreadMessage(
        threadID: String,
        text: String,
        roleID: String,
        attachmentIDs: [String] = [],
        idempotencyKey: String = UUID().uuidString.lowercased()
    ) async throws -> PureThreadSendResult {
        try await request(
            .post,
            "/threads/\(threadID)/messages",
            body: SendPureThreadMessageBody(text: text, roleID: roleID, attachmentIDs: attachmentIDs),
            timeout: Self.aiTimeout,
            headers: ["Idempotency-Key": idempotencyKey]
        )
    }
}

private struct PureThreadEmptyBody: Encodable {}
