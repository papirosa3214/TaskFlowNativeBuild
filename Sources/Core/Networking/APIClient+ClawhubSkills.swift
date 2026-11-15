import Foundation

// LOCK-clawhub-skills-20261115. Каталог навыков ClawHub на сервере
// (`server/src/routes/clawhub.ts`): поиск с кэшем, карточка с `SKILL.md`,
// установка в папку роли. Чтение — всем авторизованным, установка — владельцу.

public extension APIClient {

    /// `GET /api/skills/clawhub?q=&limit=&sort=` — поиск по каталогу.
    /// Пустой `q` — витрина по популярности.
    func clawhubSkills(query: String, limit: Int = 20,
                       sort: String = "downloads") async throws -> ClawhubCatalog {
        var items = [URLQueryItem(name: "limit", value: String(limit)),
                     URLQueryItem(name: "sort", value: sort)]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { items.insert(URLQueryItem(name: "q", value: trimmed), at: 0) }
        return try await request(.get, "/skills/clawhub", query: items)
    }

    /// `GET /api/skills/clawhub/show?ref=owner/slug` — карточка и `SKILL.md`
    /// до установки: владелец читает, что именно поставит.
    func clawhubSkillCard(ref: String) async throws -> ClawhubSkillCard {
        try await request(.get, "/skills/clawhub/show",
                          query: [URLQueryItem(name: "ref", value: ref)])
    }

    /// `GET /api/roles/:role/skills` — что уже стоит у роли (папка на сервере).
    func installedRoleSkills(role: String) async throws -> [InstalledRoleSkill] {
        struct Envelope: Decodable {
            let items: [InstalledRoleSkill]
        }
        let envelope: Envelope = try await request(.get, "/roles/\(role)/skills")
        return envelope.items
    }

    /// `POST /api/roles/:role/skills/install` — скачать навык и положить в
    /// папку роли. После успеха кэш ролей сбрасываем: карточка роли показывает
    /// навыки из того же ответа.
    @discardableResult
    func installClawhubSkill(role: String, ref: String,
                             name: String? = nil) async throws -> ClawhubInstallResult {
        var body: [String: JSONValue] = ["ref": .string(ref)]
        if let name, !name.isEmpty { body["name"] = .string(name) }
        let result: ClawhubInstallResult = try await request(
            .post, "/roles/\(role)/skills/install", body: body)
        await Self.invalidateRoles()
        return result
    }
}
