import Foundation

/// Просмотр файлов проекта (20.11.2026): папка проекта на его машине, только чтение.
struct ProjectFileEntry: Decodable, Identifiable, Hashable {
    let name: String
    let path: String
    let type: String
    let size: Int
    var id: String { path }
    var isDirectory: Bool { type == "dir" }
}

struct ProjectFilesListing: Decodable {
    let machine: String
    let root: String
    let path: String
    let entries: [ProjectFileEntry]
}

struct ProjectFileContent: Decodable {
    let path: String
    let size: Int
    let binary: Bool
    let text: String?
}

extension APIClient {
    func projectFiles(projectID: String, path: String) async throws -> ProjectFilesListing {
        try await request(.get, "/projects/\(projectID)/files", query: [URLQueryItem(name: "path", value: path)])
    }

    func projectFile(projectID: String, path: String) async throws -> ProjectFileContent {
        try await request(.get, "/projects/\(projectID)/file", query: [URLQueryItem(name: "path", value: path)])
    }
}
