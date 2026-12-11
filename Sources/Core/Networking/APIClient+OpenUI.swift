import Foundation

struct OpenUIMedia: Decodable, Sendable {
    let title: String
    let image_url: String?
    let source_url: String
    let latitude: Double?
    let longitude: Double?
    let attribution: String
}

extension APIClient {
    func openUIMedia(subject: String) async throws -> OpenUIMedia {
        try await request(.get, "/openui/media", query: [URLQueryItem(name: "q", value: subject)], caching: false)
    }
    func openUIWidget(chatID: String, messageID: String, index: Int) async throws -> OpenUIWidget {
        try await request(.get, "/chats/\(chatID)/messages/\(messageID)/openui/\(index)", caching: false)
    }
    func openUIEvent(chatID: String, messageID: String, index: Int, event: OpenUIEvent) async throws -> OpenUIEventResult {
        try await request(.post, "/chats/\(chatID)/messages/\(messageID)/openui/\(index)", body: event, caching: false)
    }
    func openUIPreview(library: String, program: String, state: [String: JSONValue] = [:], event: OpenUIEvent? = nil) async throws -> OpenUIPreviewResult {
        struct Body: Encodable { let library: String; let program: String; let state: [String: JSONValue]; let event: OpenUIEvent? }
        return try await request(.post, "/openui/preview", body: Body(library: library, program: program, state: state, event: event), caching: false)
    }
}
