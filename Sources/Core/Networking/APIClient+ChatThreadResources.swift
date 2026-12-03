import Foundation

public extension APIClient {
    /// Ресурсы треда: контекст и пороги сжатия, субагенты, коллеги по
    /// фактическим обращениям, вложения, артефакты (`GET /api/chats/:id/thread-resources`).
    func chatThreadResources(chatID: String) async throws -> ChatThreadResources {
        try await request(.get, "/chats/\(chatID)/thread-resources", caching: false)
    }

    /// Листинг рабочей папки треда (`GET /api/chats/:id/files?path=`).
    /// Сервер сам режет выход за папку — клиент путь не нормализует.
    func chatThreadFiles(chatID: String, path: String) async throws -> ChatThreadFileList {
        try await request(.get, "/chats/\(chatID)/files", query: [URLQueryItem(name: "path", value: path)], caching: false)
    }
}
