import Foundation

/// Заготовка промпта владельца («База знаний» в композере, владелец 04.12.2026).
/// Тонкий клиент: название, «когда применять» и текст приходят с сервера
/// (`prompt_snippets`), телефон только показывает и отправляет выбранное.
struct PromptSnippet: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
    /// Короткое «когда применять» — по нему владелец и выбирает.
    let whenToUse: String
    let body: String
    let sortOrder: Int
    let source: String

    enum CodingKeys: String, CodingKey {
        case id, title, body, source
        case whenToUse = "when_to_use"
        case sortOrder = "sort_order"
    }
}

/// Навык, установленный у роли: имя и описание из `SKILL.md`.
struct PromptLibrarySkill: Identifiable, Decodable, Equatable {
    var id: String { name }
    let name: String
    let description: String?
}

extension APIClient {
    /// `GET /api/prompt-snippets` — заготовки владельца. Сервер при первом
    /// заходе кладёт готовые, поэтому пустой список означает «всё удалено».
    func promptSnippets() async throws -> [PromptSnippet] {
        struct Envelope: Decodable { let items: [PromptSnippet] }
        let envelope: Envelope = try await request(.get, "/prompt-snippets")
        return envelope.items
    }

    /// `POST /api/prompt-snippets` — сохранить новую заготовку.
    @discardableResult
    func createPromptSnippet(title: String, whenToUse: String, body: String) async throws -> PromptSnippet {
        struct Body: Encodable { let title: String; let when_to_use: String; let body: String }
        struct Envelope: Decodable { let item: PromptSnippet }
        let envelope: Envelope = try await request(
            .post, "/prompt-snippets",
            body: Body(title: title, when_to_use: whenToUse, body: body))
        return envelope.item
    }

    /// `PATCH /api/prompt-snippets/:id` — правка текста или названия.
    @discardableResult
    func updatePromptSnippet(id: String, title: String, whenToUse: String, body: String) async throws -> PromptSnippet {
        struct Body: Encodable { let title: String; let when_to_use: String; let body: String }
        struct Envelope: Decodable { let item: PromptSnippet }
        let envelope: Envelope = try await request(.patch, "/prompt-snippets/\(id)", body: Body(title: title, when_to_use: whenToUse, body: body))
        return envelope.item
    }

    /// `DELETE /api/prompt-snippets/:id`.
    func deletePromptSnippet(id: String) async throws {
        struct Envelope: Decodable { let ok: Bool }
        let _: Envelope = try await request(.delete, "/prompt-snippets/\(id)")
    }

    /// `POST /api/prompt-snippets/import` — импорт из файла: JSON-массив или
    /// текстовый файл блоками «Заголовок :: когда» и телом.
    func importPromptSnippets(text: String) async throws -> Int {
        struct Body: Encodable { let text: String }
        struct Envelope: Decodable { let imported: Int; let skipped: Int }
        let envelope: Envelope = try await request(.post, "/prompt-snippets/import", body: Body(text: text))
        return envelope.imported
    }

    /// `GET /api/roles/:role/skills` — навыки роли для той же шторки.
    func promptLibrarySkills(role: String) async throws -> [PromptLibrarySkill] {
        struct Envelope: Decodable { let items: [PromptLibrarySkill] }
        let envelope: Envelope = try await request(.get, "/roles/\(role)/skills")
        return envelope.items
    }
}

// MARK: - Chat Workflows (владелец 20.12.2026)

struct ChatWorkflowToggle: Identifiable, Decodable, Equatable {
    let id: String
    let title: String
    let enabled: Bool
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, title, enabled
        case updatedAt = "updated_at"
    }
}

extension APIClient {
    func chatWorkflows(chatID: String) async throws -> [ChatWorkflowToggle] {
        struct Envelope: Decodable { let workflows: [ChatWorkflowToggle] }
        let envelope: Envelope = try await request(.get, "/threads/\(chatID)/workflows")
        return envelope.workflows
    }

    func setChatWorkflowEnabled(chatID: String, workflowID: String, enabled: Bool) async throws {
        struct Body: Encodable { let enabled: Bool }
        struct Envelope: Decodable { let ok: Bool? }
        let _: Envelope = try await request(.put, "/threads/\(chatID)/workflows/\(workflowID)", body: Body(enabled: enabled))
    }
}
