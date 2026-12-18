import Foundation

/// Метаданные строки для действий композера; тело ответа не разбирается.
struct ChatV1ComposerMessage: Decodable, Equatable, QuickReplyMessage {
    let id: String
    let fromUserID: String?
    let text: String?
    let quickReplies: [String]?
    let isSessionMarker: Bool?

    enum CodingKeys: String, CodingKey {
        case id, text
        case fromUserID = "from_user_id"
        case quickReplies = "quick_replies"
        case isSessionMarker = "is_session_marker"
    }

    static func decode(_ payload: Data) -> Self? {
        try? JSONDecoder().decode(Self.self, from: payload)
    }
}
