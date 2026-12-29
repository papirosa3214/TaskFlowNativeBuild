import Foundation

/// Тип события v1. Wire-строка строгая, с точкой; версия проверяется
/// отдельно полем `schema_version`.
public enum MessageEventTypeV1: String, Equatable, Sendable {
    case messageStart = "message.start"
    case blockStart = "block.start"
    case blockUpdate = "block.update"
    case blockDelta = "block.delta"
    case blockComplete = "block.complete"
    case messageComplete = "message.complete"
    case messageError = "message.error"
}

/// Конверт события v1: идентичность, позиция и типизированный payload.
/// Только проверка wire-контракта. Порядок, дедупликация, буферы, сеть,
/// таймеры и локальная сборка Markdown — обязанности отдельных модулей.
public struct MessageEventV1: Equatable, Sendable, JSONValueDecodable {
    public let schemaVersion: Int
    public let eventID: String
    public let conversationID: String
    public let messageID: String
    public let seq: Int
    public let messageRevision: Int
    public let type: MessageEventTypeV1
    public let payload: MessageEventPayloadV1

    public init(
        schemaVersion: Int = 1,
        eventID: String,
        conversationID: String,
        messageID: String,
        seq: Int,
        messageRevision: Int,
        type: MessageEventTypeV1,
        payload: MessageEventPayloadV1
    ) {
        self.schemaVersion = schemaVersion
        self.eventID = eventID
        self.conversationID = conversationID
        self.messageID = messageID
        self.seq = seq
        self.messageRevision = messageRevision
        self.type = type
        self.payload = payload
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              MessageV1Validation.safeInteger(object["schema_version"], minimum: 1) == 1,
              let eventID = MessageV1Validation.nonBlankString(object["event_id"]),
              let conversationID = MessageV1Validation.nonBlankString(object["conversation_id"]),
              let messageID = MessageV1Validation.nonBlankString(object["message_id"]),
              let seq = MessageV1Validation.safeInteger(object["seq"], minimum: 1),
              let messageRevision = MessageV1Validation.safeInteger(object["message_revision"], minimum: 1),
              let typeText = object["type"]?.stringValue,
              let type = MessageEventTypeV1(rawValue: typeText),
              let payloadJSON = object["payload"],
              payloadJSON.objectValue != nil,
              let payload = MessageEventPayloadV1(json: payloadJSON, type: type)
        else { return nil }

        // message.start открывает последовательность сообщения.
        if type == .messageStart, seq != 1 { return nil }

        guard Self.payload(payload, matches: type, conversationID: conversationID,
                           messageID: messageID, seq: seq, messageRevision: messageRevision)
        else { return nil }

        self.init(
            eventID: eventID,
            conversationID: conversationID,
            messageID: messageID,
            seq: seq,
            messageRevision: messageRevision,
            type: type,
            payload: payload
        )
    }

    /// Полный снимок в payload обязан совпадать с конвертом по разговору,
    /// сообщению, ревизии и позиции. Для блочных событий таких сверок нет.
    private static func payload(
        _ payload: MessageEventPayloadV1,
        matches type: MessageEventTypeV1,
        conversationID: String,
        messageID: String,
        seq: Int,
        messageRevision: Int
    ) -> Bool {
        let message: ChatMessageV1
        switch (type, payload) {
        case let (.messageStart, .messageStart(value)),
             let (.messageComplete, .messageComplete(value)),
             let (.messageError, .messageError(value, _, _)):
            message = value
        case (.blockStart, .blockStart),
             (.blockUpdate, .blockUpdate),
             (.blockDelta, .blockDelta),
             (.blockComplete, .blockComplete):
            return true
        default:
            return false
        }

        return message.conversationID == conversationID
            && message.messageID == messageID
            && message.revision == messageRevision
            && message.eventSeq == seq
    }
}
