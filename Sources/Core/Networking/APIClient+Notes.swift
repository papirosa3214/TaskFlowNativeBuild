import Foundation

/// Заметки и дневник — spec/API.md §5.9. ⚠️ Не проверено исчерпывающе, принимает
/// ли `POST`/`PATCH` markdown симметрично тому, как отдаёт `GET ?format=markdown`
/// (spec §10) — здесь заложена только TipTap JSON-форма записи как основная,
/// задокументированная спекой; экрану «Заметки» (Волна 2) стоит перепроверить
/// на живом сервере перед тем, как полагаться на приём markdown при записи.
public extension APIClient {

    /// `format: "markdown"` — сервер ДОБАВЛЯЕТ поле `note.markdown` с результатом
    /// конвертации, а `content` оставляет сырым TipTap JSON. Читать надо
    /// `note.markdown` (проверено живым запросом 08.09.2026).
    func note(id: String, format: String? = nil) async throws -> ApiNote {
        var query: [URLQueryItem] = []
        if let format { query.append(URLQueryItem(name: "format", value: format)) }
        return try await request(.get, "/notes/\(id)", query: query)
    }

    /// Чистое преобразование: не создаёт заметку и не меняет БД.
    func markdownDocument(_ markdown: String) async throws -> JSONValue {
        struct Response: Decodable { let doc: JSONValue }
        let response: Response = try await request(.post, "/notes/markdown-to-doc",
                                                   body: ["markdown": JSONValue.string(markdown)])
        return response.doc
    }

    func createNote(folderId: Int? = nil, content: JSONValue) async throws -> ApiNote {
        // Сервер хранит TipTap как JSON-строку, не как пустую строку.
        // Нормализуем общий путь создания (из базы, папки и проекта).
        let documentContent: JSONValue = content == .string("")
            ? .string(NoteDocument.empty.encodeToJSONString()) : content
        var body: [String: JSONValue] = ["content": documentContent]
        if let folderId { body["folder_id"] = .number(Double(folderId)) }
        return try await request(.post, "/notes", body: body)
    }

    func patchNote(id: String, fields: [String: JSONValue]) async throws -> ApiNote {
        try await request(.patch, "/notes/\(id)", body: fields)
    }

    /// Ответ обёрнут в объект `{ "folders": [...] }`, не голый массив — та же
    /// форма, что уже подтверждена для `GET /notes` → `{ "notes": [...] }`
    /// (см. `APIClient+NotesJournal.swift`, `NoteListResponse`). Раньше ждали `[ApiJournalFolder]`
    /// напрямую — декодер видел объект вместо массива и ронял запрос целиком:
    /// «Документация» проекта не могла открыться ни на одну папку (просьба
    /// владельца 03.09.2026, подтверждено кадром с текстом реальной ошибки —
    /// `DecodingError.typeMismatch: expected Array, found a dictionary`).
    private struct JournalFoldersResponse: Decodable { let folders: [ApiJournalFolder] }

    func journalFolders() async throws -> [ApiJournalFolder] {
        let response: JournalFoldersResponse = try await request(.get, "/journal/folders")
        return response.folders
    }

    /// Прошлый ответ `GET /journal/folders` из кэша — показать папки до сети.
    func cachedJournalFolders() -> [ApiJournalFolder]? {
        cached(JournalFoldersResponse.self, "/journal/folders")?.folders
    }

    func createJournalFolder(name: String, parentId: Int? = nil) async throws -> ApiJournalFolder {
        var body: [String: JSONValue] = ["name": .string(name)]
        if let parentId { body["parent_id"] = .number(Double(parentId)) }
        return try await request(.post, "/journal/folders", body: body)
    }

    /// Сервер проверяет цикл (нельзя сделать папку потомком самой себя) — 400.
    func patchJournalFolder(id: Int, fields: [String: JSONValue]) async throws -> ApiJournalFolder {
        try await request(.patch, "/journal/folders/\(id)", body: fields)
    }

    func deleteJournalFolder(id: Int) async throws {
        let _: APIOkResponse = try await request(.delete, "/journal/folders/\(id)")
    }
}
