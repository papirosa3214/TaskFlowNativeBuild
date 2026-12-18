import Foundation

/// Раздел хранит ссылки на разговоры. История разговора остаётся одна.
struct ChatSection: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let position: Int
    let chatIDs: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, position
        case chatIDs = "chat_ids"
    }
}

struct ChatSectionEnvelope: Decodable { let section: ChatSection }
struct ChatSectionsEnvelope: Decodable { let sections: [ChatSection] }
struct ChatSectionUpdate: Encodable {
    let name: String
    let chat_ids: [String]
}

/// Per-device presentation only; never edits server memberships.
struct ChatSectionVisibility {
    var hiddenTabs: Set<String>
    var rolesHidingSectionChats: Set<String>

    func visibleTabs(_ sections: [ChatSection]) -> [ChatSection] {
        sections.filter { !hiddenTabs.contains($0.id) }
    }

    func excludedChatIDs(forRole id: String?, sections: [ChatSection]) -> Set<String> {
        guard let id, rolesHidingSectionChats.contains(id) else { return [] }
        return Set(sections.flatMap(\.chatIDs))
    }

    static func decodeIDs(_ raw: String) -> Set<String> {
        Set(raw.split(separator: ",").map(String.init))
    }

    static func encodeIDs(_ ids: Set<String>) -> String {
        ids.sorted().joined(separator: ",")
    }
}

/// Built-in catalog choices are not part of the server folder collection.
enum ChatCatalogSection {
    static let unread = "builtin:unread"

    static func tabIDs(_ sections: [ChatSection]) -> [String] {
        ["", unread] + sections.map(\.id)
    }

    static func selection(_ id: String, available sections: [ChatSection]) -> String {
        tabIDs(sections).contains(id) ? id : ""
    }

    static func unreadIncludes(_ unread: Int, roomKind: String?, taskID: String?, archived: Bool) -> Bool {
        unread > 0 && !archived && taskID == nil && roomKind != "task"
    }
}
