import Foundation

/// Рабочая папка чата (`GET/PUT /api/chats/:id/workspace`,
/// LOCK-CHAT-WORKSPACE-20261027). Выбор — из папок проектов на сервере;
/// репозиторий сервера роль правит в своей копии на ветке `branch`.
struct ChatWorkspaceState: Decodable, Sendable, Equatable {
    struct Option: Decodable, Sendable, Equatable, Identifiable {
        let name: String
        let git: Bool
        /// Репозиторий сервера: роль работает в копии, не в живом дереве.
        let copy: Bool
        var id: String { name }
        /// Подпись под названием в меню.
        var subtitle: String? { copy ? "копия, ветка своя" : nil }
    }

    /// nil — по умолчанию: домашняя папка роли.
    let selected: String?
    let branch: String?
    let options: [Option]
    let environmentId: String?
    let environmentName: String?
    let environmentLocked: Bool?

    enum CodingKeys: String, CodingKey {
        case selected, branch, options
        case environmentId = "environment_id"
        case environmentName = "environment_name"
        case environmentLocked = "environment_locked"
    }

    /// На чипе — последнее имя пути: «New-Todoist/server» → «server».
    var title: String { selected.map { ($0 as NSString).lastPathComponent } ?? "Папка" }
}

/// Одна папка в обзоре (`GET /api/chats/:id/workspace/browse?path=`).
struct ChatFolderListing: Decodable, Sendable, Equatable {
    struct Entry: Decodable, Sendable, Equatable, Identifiable {
        let name: String
        /// Путь от корня проектов — его и сохраняет выбор.
        let path: String
        let git: Bool
        var id: String { path }
    }

    /// "" — корень проектов.
    let path: String
    /// Куда «наверх»; nil — уже в корне.
    let parent: String?
    let entries: [Entry]

    var title: String { path.isEmpty ? "Проекты" : (path as NSString).lastPathComponent }
}

struct ChatRemoteEnvironment: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let roots: [String]
}

struct ChatRemotePlacementStatus: Decodable, Sendable {
    let enabled: Bool
    let environments: [ChatRemoteEnvironment]
}

struct ChatRemoteSelection: Encodable, Sendable {
    let environmentID: String?
    let root: String?
    enum CodingKeys: String, CodingKey {
        case environmentID = "environment_id"
        case root = "workspace_root"
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(environmentID, forKey: .environmentID)
        try container.encode(root, forKey: .root)
    }
}
