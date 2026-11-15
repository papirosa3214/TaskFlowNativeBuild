import Foundation

// LOCK-clawhub-skills-20261115, клиентская половина. Каталог навыков ClawHub —
// источник сервера (`server/src/routes/clawhub.ts`), приложение только
// показывает готовые структуры и просит установить.
//
// Установка = запись папки `~/taskflow/roles/<роль>/skills/<имя>/SKILL.md` на
// сервере. Никакой предметной логики на телефоне: всё разбирает сервер.

/// Один навык в каталоге. Ссылка всегда `owner/slug`: слаг в ClawHub не
/// уникален, без владельца скачивание не работает.
public struct ClawhubSkill: Codable, Sendable, Hashable, Identifiable {
    public let ref: String
    public let slug: String
    public let owner: String
    public let name: String
    public let summary: String
    public let downloads: Int
    public let stars: Int
    public let url: String

    public var id: String { ref }

    /// «492 992 загрузок» в русской локали, без хвоста «0 загрузок».
    public var downloadsText: String? {
        guard downloads > 0 else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = " "
        formatter.locale = Locale(identifier: "ru_RU")
        let number = formatter.string(from: NSNumber(value: downloads)) ?? String(downloads)
        return "\(number) загрузок"
    }
}

/// Ответ `GET /api/skills/clawhub`.
public struct ClawhubCatalog: Decodable, Sendable {
    public let items: [ClawhubSkill]
    public let query: String?
    public let sort: String?
}

/// Ответ `GET /api/skills/clawhub/show` — карточка до установки.
public struct ClawhubSkillCard: Decodable, Sendable, Identifiable {
    public let item: ClawhubSkill?
    public let skillMd: String
    public let canonicalUrl: String

    /// Лист открывается по значению — ключ берём из канонического адреса.
    public var id: String { canonicalUrl }

    enum CodingKeys: String, CodingKey {
        case item
        case skillMd
        case canonicalUrl
    }
}

/// Ответ `POST /api/roles/:role/skills/install`.
public struct ClawhubInstallResult: Decodable, Sendable {
    public let ok: Bool
    public let role: String?
    public let name: String?
    public let ref: String?
    public let path: String?
    public let files: Int?
    public let note: String?

    /// Строка для карточки после установки: «навык <имя> у роли <роль>, файлов: N».
    public var summaryText: String {
        let name = self.name ?? "—"
        let role = self.role ?? "—"
        if let files { return "\(name) установлен роли \(role), файлов: \(files)" }
        return "\(name) установлен роли \(role)"
    }
}

/// Навык, уже стоящий у роли (`GET /api/roles/:role/skills`), — читается из
/// папки на сервере, а не из БД.
public struct InstalledRoleSkill: Decodable, Sendable, Hashable, Identifiable {
    public let name: String
    public let description: String?

    public var id: String { name }
}

extension ClawhubSkill {
    /// Навык уже установлен этой роли? Сравнение по имени папки: сервер
    /// кладёт навык под именем слага, если `name` не задан.
    public func isInstalled(in installed: [InstalledRoleSkill]) -> Bool {
        installed.contains { $0.name == slug }
    }
}
