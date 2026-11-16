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
