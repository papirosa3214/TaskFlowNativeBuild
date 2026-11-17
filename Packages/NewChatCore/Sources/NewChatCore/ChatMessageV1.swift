import Foundation

public enum MessageRoleV1: String, Equatable, Sendable {
    case user
    case assistant
    case system
    case tool
}

public enum MessageStatusV1: String, Equatable, Sendable {
    case streaming
    case complete
    case error
    case cancelled
}

/// Общее сообщение чата v1. Только данные и проверка wire-контракта:
/// никакого UI, сети или runtime-подключения. Граница текста: он приходит
/// одним Markdown-полем `content`; остальное — своими типами блоков с
/// JSON-payload. Готовой раскладки текста телефон не получает, путь
/// отрисовки один — разбор Markdown на устройстве.
public struct ChatMessageV1: Equatable, Sendable, JSONValueDecodable {
    public let schemaVersion: Int
    public let conversationID: String
    public let messageID: String
    public let revision: Int
    public let eventSeq: Int
    public let role: MessageRoleV1
    public let status: MessageStatusV1
    public let origin: MessageOriginV1
    public let blocks: [MessageBlockV1]
    /// Ответ сохранён частично: поле есть только у сохранённой строки истории
    /// (`partial` строки), на провод v1 оно не попадает. Живой поток к
    /// `message.complete` всегда полон, поэтому у события там `false`.
    public let partial: Bool

    public init(
        schemaVersion: Int = 1,
        conversationID: String,
        messageID: String,
        revision: Int,
        eventSeq: Int,
        role: MessageRoleV1,
        status: MessageStatusV1,
        origin: MessageOriginV1,
        blocks: [MessageBlockV1],
        partial: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.conversationID = conversationID
        self.messageID = messageID
        self.revision = revision
        self.eventSeq = eventSeq
        self.role = role
        self.status = status
        self.origin = origin
        self.blocks = blocks
        self.partial = partial
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              MessageV1Validation.safeInteger(object["schema_version"], minimum: 1) == 1,
              let conversationID = MessageV1Validation.nonBlankString(object["conversation_id"]),
              let messageID = MessageV1Validation.nonBlankString(object["message_id"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let eventSeq = MessageV1Validation.safeInteger(object["event_seq"], minimum: 0),
              let roleText = object["role"]?.stringValue,
              let role = MessageRoleV1(rawValue: roleText),
              let statusText = object["status"]?.stringValue,
              let status = MessageStatusV1(rawValue: statusText),
              let originJSON = object["origin"],
              let origin = MessageOriginV1(json: originJSON),
              let blockValues = object["blocks"]?.arrayValue
        else { return nil }

        var blocks: [MessageBlockV1] = []
        blocks.reserveCapacity(blockValues.count)
        var blockIDs = Set<String>()
        for value in blockValues {
            guard let block = MessageBlockV1(json: value),
                  blockIDs.insert(block.blockID).inserted
            else { return nil }
            blocks.append(block)
        }

        guard Self.origin(origin.kind, matches: role) else { return nil }

        self.init(
            conversationID: conversationID,
            messageID: messageID,
            revision: revision,
            eventSeq: eventSeq,
            role: role,
            status: status,
            origin: origin,
            blocks: blocks
        )
    }

    /// owner→user, assistant→assistant, internal→system, tool→tool;
    /// legacy допускает любой валидный role.
    private static func origin(_ kind: MessageOriginKindV1, matches role: MessageRoleV1) -> Bool {
        switch kind {
        case .owner: role == .user
        case .assistant: role == .assistant
        case .internal: role == .system
        case .tool: role == .tool
        case .legacy: true
        }
    }
}
