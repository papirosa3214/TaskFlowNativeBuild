import Foundation

/// Краткоживущая запись доставки в chat_v1_draft, а не вторая лента.
/// Все параметры повтора фиксируются при нажатии, включая модель и ответ.
struct ChatV1Outgoing: Codable, Equatable {
    let id: String
    let chatID: String
    let text: String
    let attachmentIDs: [String]
    let mode: String
    let executionMode: String?
    let model: String?
    let replyToMessageID: String?
    let userID: String?
    let userName: String?
    var replaceGoalID: String? = nil
    var failed = false
    var acceptedPayload: Data? = nil
    var queued = false

    func payload() throws -> Data {
        let record = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self))
        var json: [String: Any] = [
            "schema_version": 1, "conversation_id": chatID, "message_id": id,
            "role": "user", "status": "complete", "event_seq": 0, "revision": 1,
            "origin": ["kind": "owner", "run_id": NSNull(), "input_message_id": NSNull()],
            "id": id, "text": text, "local_outgoing": record,
            "blocks": [["block_id": id + ":text", "type": "text", "revision": 1,
                        "status": "complete", "format": "markdown", "content": text]]
        ]
        if let userID { json["from_user_id"] = userID }
        if let userName { json["from_user_name"] = userName }
        return try JSONSerialization.data(withJSONObject: json)
    }

    /// История может прийти до ответа POST или после его таймаута.
    /// Buzz подтверждает точную отправку; прежний чат сохраняет старое
    /// сопоставление для строк без ID отправки.
    func matchesSaved(_ payload: Data) -> Bool {
        struct Attachment: Decodable { let id: String }
        struct Saved: Decodable {
            let id: String
            let client_send_id: String?
            let chat_id: String?
            let text: String?
            let from_user_id: String?
            let reply_to_message_id: String?
            let attachments: [Attachment]?
        }
        guard let saved = try? JSONDecoder().decode(Saved.self, from: payload) else { return false }
        if let clientSendID = saved.client_send_id {
            guard let userID, !userID.isEmpty else { return false }
            return clientSendID == id && saved.from_user_id == userID && saved.chat_id == chatID
        }
        guard !failed else { return false }
        if let acceptedPayload {
            struct Accepted: Decodable { let message: Saved }
            return (try? JSONDecoder().decode(Accepted.self, from: acceptedPayload))?.message.id == saved.id
        }
        guard let userID, !userID.isEmpty else { return false }
        return saved.from_user_id == userID && saved.text == text
            && saved.reply_to_message_id == replyToMessageID
            && (saved.attachments ?? []).map(\.id) == attachmentIDs
    }

    static func decode(_ payload: Data) -> Self? {
        struct Envelope: Decodable { let local_outgoing: ChatV1Outgoing? }
        return (try? JSONDecoder().decode(Envelope.self, from: payload))?.local_outgoing
    }
}
