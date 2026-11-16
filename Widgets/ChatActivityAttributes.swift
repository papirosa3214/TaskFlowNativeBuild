import ActivityKit
import Foundation

/// Только данные для нативного отображения: сервер сохраняет смысл и состояние чата.
struct ChatActivitySnapshot: Codable, Hashable, Sendable {
    var title: String
    var working: Bool
    var turnID: String
    var startedAt: Double
    var actionTitle: String
    var actionSymbol: String
    var explanation: String?
    var avatarSlug: String
    var planDone: Int
    var planTotal: Int
    var agents: Int
    var queued: Int
}

struct ChatActivityTypography: Codable, Hashable, Sendable {
    struct Style: Codable, Hashable, Sendable {
        var regular: String?
        var bold: String?
        var size: Double
    }
    var heading: Style
    var body: Style
    var meta: Style
}

struct ChatActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var snapshot: ChatActivitySnapshot
        var typography: ChatActivityTypography
        var endedAt: Date?
    }
    let kind: String
    let chatID: String
}
