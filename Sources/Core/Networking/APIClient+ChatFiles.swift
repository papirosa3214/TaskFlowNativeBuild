import Foundation

extension APIClient {
    /// Что это за файл: проект, машина или сервер (сервер решает по известным папкам).
    func resolveChatFile(path: String, chatID: String?) async throws -> ChatFileResolve {
        var query = [URLQueryItem(name: "path", value: path)]
        if let chatID, !chatID.isEmpty { query.append(URLQueryItem(name: "chat_id", value: chatID)) }
        return try await request(.get, "/files/resolve", query: query)
    }

    /// Текст файла вне проекта. Файл машины читает сервер через её хост.
    func chatFileText(path: String, chatID: String?) async throws -> ChatFileText {
        var query = [URLQueryItem(name: "path", value: path)]
        if let chatID, !chatID.isEmpty { query.append(URLQueryItem(name: "chat_id", value: chatID)) }
        return try await request(.get, "/files/text", query: query, caching: false)
    }
}
