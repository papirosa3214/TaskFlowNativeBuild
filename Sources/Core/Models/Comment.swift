import Foundation

/// `ApiComment` — spec/API.md §3.6: поля `comments` + join `user_name/_color/
/// _avatar_url/_initials` + опциональные вложения.
public struct ApiComment: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public let taskId: String?
    public let userId: String?
    public let text: String
    /// Текст, уже разобранный сервером (26.10.2026); nil — старый сервер.
    public var textBlocks: [JSONValue]? = nil
    public let createdAt: String?
    public let userName: String?
    public let userColor: String?
    public let userAvatarUrl: String?
    public let userInitials: String?
    public let attachments: [ApiAttachment]?
    /// Кому адресован комментарий (владелец 19.11.2026, сервер `bc01e176`):
    /// роль спросила роль. Сервер JOIN'ит пользователя-адресата. У обычного
    /// комментария поля нет — терпимо декодируем в `nil`.
    public let addresseeId: String?
    public let addresseeName: String?
    public let addresseeRole: String?
    /// На какой комментарий это ответ (по нему лента рисует цитату
    /// «В ответ на: …»). У обычного комментария — `nil`.
    public let replyToId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case taskId = "task_id"
        case userId = "user_id"
        case text
        case textBlocks = "text_blocks"
        case createdAt = "created_at"
        case userName = "user_name"
        case userColor = "user_color"
        case userAvatarUrl = "user_avatar_url"
        case userInitials = "user_initials"
        case attachments
        case addresseeId = "addressee_id"
        case addresseeName = "addressee_name"
        case addresseeRole = "addressee_role"
        case replyToId = "reply_to_id"
    }

    public var createdAtDate: Date? { DateFormats.sqliteUTC(createdAt) }
}
