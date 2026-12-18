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

public extension APIClient {
    /// Каталог чистых тредов текущего владельца, newest first.
    func pureThreads() async throws -> [PureThread] {
        let response: PureThreadsEnvelope = try await request(.get, "/threads")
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
        limit: Int? = nil
    ) async throws -> PureThreadMessagesPage {
        var query: [URLQueryItem] = []
        if let before { query.append(URLQueryItem(name: "before", value: String(before))) }
        if let after { query.append(URLQueryItem(name: "after", value: String(after))) }
        if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        return try await request(.get, "/threads/\(threadID)/messages", query: query)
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
