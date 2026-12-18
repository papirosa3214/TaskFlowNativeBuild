import Foundation

private struct ChatThreadArtifactContent: Decodable { let content: String }

public extension APIClient {
    func chatThreadArtifact(chatID: String, artifactID: String) async throws -> String {
        let value: ChatThreadArtifactContent = try await request(.get, "/threads/\(chatID)/artifacts/\(artifactID)/content", caching: false)
        return value.content
    }

    /// Ресурсы треда: контекст и пороги сжатия, субагенты, коллеги по
    /// фактическим обращениям, вложения, артефакты (`GET /api/chats/:id/thread-resources`).
    func chatThreadResources(chatID: String) async throws -> ChatThreadResources {
        try await request(.get, "/threads/\(chatID)/thread-resources", caching: false)
    }

    /// Листинг рабочей папки треда (`GET /api/chats/:id/files?path=`).
    /// Сервер сам режет выход за папку — клиент путь не нормализует.
    func chatThreadFiles(chatID: String, path: String) async throws -> ChatThreadFileList {
        try await request(.get, "/threads/\(chatID)/files", query: [URLQueryItem(name: "path", value: path)], caching: false)
    }
}
