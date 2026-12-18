import Foundation

/// Ресурсы треда для верхнего меню Chat V1: ответ
/// `GET /api/chats/:id/thread-resources` (Task 1 плана
/// `docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`).
///
/// Клиент ничего не досчитывает: пороги сжатия приходят подтверждёнными или
/// `unknown`. «Неизвестно» остаётся неизвестным — экран так и пишет, вместо
/// выдуманного процента.
public struct ChatThreadResources: Decodable, Sendable {
    public struct Context: Decodable, Sendable {
        public typealias Compaction = ChatCompactionSnapshot

        public let status: String
        public let tokens: Int?
        public let contextWindow: Int?
        public let measuredAt: String?
        public let compaction: Compaction

        enum CodingKeys: String, CodingKey {
            case status, tokens, measuredAt, compaction
            case contextWindow = "contextWindow"
        }
    }

    public struct Subagent: Decodable, Identifiable, Sendable {
        public let chatID: String
        public let title: String?
        public let kind: String
        public var state: String? = nil

        public var id: String { chatID }
        enum CodingKeys: String, CodingKey { case chatID, title, kind, state }
    }

    public struct Colleague: Decodable, Identifiable, Sendable {
        public let roleID: String
        public let title: String?
        public let direction: String
        public let count: Int
        public var chatID: String? = nil
        public var messageID: String? = nil

        public var id: String { "\(roleID):\(direction)" }
        enum CodingKeys: String, CodingKey { case roleID, title, direction, count, chatID, messageID }
    }

    public struct Attachment: Decodable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let mime: String?
        public let size: Int?
    }

    public struct Artifact: Decodable, Identifiable, Sendable {
        public let id: String
        public let kind: String?
        public let title: String?
        public let path: String
        public var url: String? = nil
    }

    public let chatID: String
    public let context: Context
    public let subagents: [Subagent]
    public let colleagues: [Colleague]
    public let attachments: [Attachment]
    public let artifacts: [Artifact]

    enum CodingKeys: String, CodingKey {
        case chatID = "chat_id"
        case context, subagents, colleagues, attachments, artifacts
    }
}

/// Ответ `GET /api/chats/:id/files` — листинг рабочей папки треда.
public struct ChatThreadFileList: Decodable, Sendable {
    public struct Entry: Decodable, Identifiable, Sendable {
        public let name: String
        public let kind: String
        public var path: String? = nil
        public var id: String { "\(kind):\(name)" }
    }

    public let path: String
    public var root: String? = nil
    public var parent: String? = nil
    public let kind: String
    public let entries: [Entry]?
    public let size: Int?
}
