import Foundation

// GET /api/attention: tickets — открытые обращения к владельцу (30.10.2026).
// Группы статусов ниже сохранены для совместимости со старым сервером;
// новый экран не выдаёт их за входящие обращения.
//
// Модели вынесены из экрана, чтобы контракт можно было проверить на хосте:
// сервер отдаёт наводящую строку (`hint`) — что делать с задачей, не открывая
// карточку, и данные для строки как в остальных списках (роль, приоритет,
// шаги). Старого сервера без этих полей клиент переживает: их просто нет.

struct ApiAttentionTask: Decodable, Identifiable {
    let id: String
    let title: String
    let project: String?
    let role: String?
    let age_seconds: Int?
    let overdue: Bool?
    /// Наводящая строка: что делать с задачей прямо сейчас.
    let hint: String?
    /// Идентификатор исполнителя (`role_qa`, `u-secretary`) — по нему
    /// телефон рисует аватар роли.
    let role_id: String?
    /// Приоритет задачи (1 — срочный … 4 — низкий).
    let priority: Int?
    /// Шаги задачи: сколько всего и сколько закрыто.
    let subtask_total: Int?
    let subtask_done: Int?

    /// Что рисуем под названием задачи. Пустая строка не рисуется вовсе.
    var hintLine: String? {
        guard let hint else { return nil }
        let trimmed = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Инициалы для аватара, когда картинки роли нет: первые буквы двух
    /// первых слов названия роли («Лайф-тестировщик» → «ЛТ»).
    var roleInitials: String? {
        guard let role, !role.isEmpty else { return nil }
        let words = role
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .prefix(2)
        guard !words.isEmpty else { return nil }
        return words.compactMap { $0.first }.map(String.init).joined().uppercased()
    }
}

struct ApiAttentionGroup: Decodable, Identifiable {
    let key: String
    let title: String
    let count: Int
    let tasks: [ApiAttentionTask]
    /// Идентификатор для `ForEach` — ключ группы. Без него структура не
    /// соответствует `Identifiable`, и проект не собирается (внесено
    /// коммитом b5cce4a6 29.10.2026).
    var id: String { key }
}

struct ApiAttention: Decodable {
    let ok: Bool
    let groups: [ApiAttentionGroup]
    /// nil means the server still exposes the old task-status feed.
    let tickets: [ApiAttentionTicket]?
}

enum AttentionTicketAction: Equatable {
    case answer(chatID: String?, questionID: String)
    case task(String)
    case chat(String)
    case link(URL)
    case plannotator(PlannotatorMailRoute)
}

struct PlannotatorMailRoute: Hashable {
    let id: String
    let originalURL: URL?

    var endpoint: String { "/attention/plannotator/" + id }
}

struct PlannotatorMail: Decodable {
    let id: String
    let title: String
    let project: String?
    var messages: [PlannotatorMailMessage]
    let reply_to: String?
}

struct PlannotatorMailMessage: Decodable, Identifiable {
    let id: String
    let body: String
    let author: String
    let from_owner: Bool
    let created_at: String?

    var date: Date? {
        guard let created_at else { return nil }
        return try? Date(created_at, strategy: .iso8601)
    }
}

struct PlannotatorMailReply: Encodable, Equatable {
    let message_id: String
    let body: String
    let request_id: String

    static func make(body: String, target: String?, retry: Self?) -> Self? {
        let cleaned = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.utf16.count <= 12_000 else { return nil }
        if let retry, retry.body == cleaned { return retry }
        guard let target else { return nil }
        return Self(message_id: target, body: cleaned, request_id: UUID().uuidString.lowercased())
    }
}

struct PlannotatorMailReceipt: Decodable {
    let message: PlannotatorMailMessage
}

struct ApiAttentionTicket: Decodable, Identifiable {
    let id: String
    let kind: String
    let title: String
    let body: String
    let role: String?
    let role_id: String?
    let task_id: String?
    let chat_id: String?
    let context_title: String?
    let project: String?
    let created_at: String
    let question: ChatQuestion?
    let link: String?

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, body, role, role_id, task_id, chat_id, context_title, project, created_at, question, link
    }

    /// Терпимый разбор (владелец 19.11.2026): сервер добавляет новые виды
    /// обращений (`blocked`, `alert` и следующие), и неизвестный вид не должен
    /// ронять весь список — он просто рисуется как «Нужно решение» без
    /// действия. Отсутствующие строки тоже не ошибка декодирования.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        body = (try? c.decode(String.self, forKey: .body)) ?? ""
        role = try? c.decodeIfPresent(String.self, forKey: .role)
        role_id = try? c.decodeIfPresent(String.self, forKey: .role_id)
        task_id = try? c.decodeIfPresent(String.self, forKey: .task_id)
        chat_id = try? c.decodeIfPresent(String.self, forKey: .chat_id)
        context_title = try? c.decodeIfPresent(String.self, forKey: .context_title)
        project = try? c.decodeIfPresent(String.self, forKey: .project)
        created_at = (try? c.decode(String.self, forKey: .created_at)) ?? ""
        question = try? c.decodeIfPresent(ChatQuestion.self, forKey: .question)
        link = try? c.decodeIfPresent(String.self, forKey: .link)
    }

    var seenKey: String {
        if kind == "thread", id.hasPrefix("plannotator:"), !created_at.isEmpty {
            return id + "@" + created_at
        }
        return id
    }

    var createdDate: Date? {
        guard !created_at.isEmpty else { return nil }
        let normalized = created_at.contains("T") ? created_at : created_at.replacingOccurrences(of: " ", with: "T") + "Z"
        return try? Date(normalized, strategy: .iso8601)
    }

    var action: AttentionTicketAction? {
        func nonempty(_ value: String?) -> String? {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return value
        }
        // Вопрос — запись в таблице: отвечать можно и без чата (13.11.2026).
        if let question, question.status == "open",
           nonempty(question.id) != nil, !question.questions.isEmpty {
            return .answer(chatID: nonempty(chat_id), questionID: question.id)
        }
        if kind == "thread", id.hasPrefix("plannotator:") {
            let thread = String(id.dropFirst("plannotator:".count))
            guard thread.range(of: #"^[A-Za-z0-9_]{1,120}$"#, options: .regularExpression) != nil else { return nil }
            let original = nonempty(link).flatMap(URL.init(string:)).flatMap { url -> URL? in
                guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                      url.host != nil, url.user == nil, url.password == nil else { return nil }
                return url
            }
            return .plannotator(.init(id: thread, originalURL: original))
        }
        if kind == "thread", let linkStr = nonempty(link), let url = URL(string: linkStr) { return .link(url) }
        if let taskID = nonempty(task_id) { return .task(taskID) }
        if let chatID = nonempty(chat_id) { return .chat(chatID) }
        return nil
    }

    var kindTitle: String {
        switch kind {
        case "question": "Вопрос"
        case "approval": "Согласование"
        case "blocked": "Блокировка"
        case "alert": "Тревога TaskFlow"
        case "thread": "Письмо Plannotator"
        default: "Нужно решение"
        }
    }

    /// Системная тревога TaskFlow: автослияние, очередь ролей, выкладка,
    /// доставка. Пишет её сервер, чинят внешние агенты (владелец 19.11.2026).
    var isAlert: Bool { kind == "alert" }

    /// The same brief for every ticket. Source names and full text live at the destination.
    var cardTitle: String {
        switch kind {
        case "question": "Нужен ответ"
        case "approval": id.hasPrefix("plan-op:") ? "Изменить план" : "Согласовать план"
        case "decision": "Ход заблокирован"
        case "blocked": "Работа остановлена"
        case "alert": "Тревога TaskFlow"
        case "thread": "Письмо Plannotator"
        default: "Нужно решение"
        }
    }

    var sourceTitle: String {
        if kind == "question", chat_id?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return "В чате"
        }
        switch action {
        case .answer, .chat: return "В чате"
        case .task: return "По задаче"
        case .plannotator, .link: return "Письмо Plannotator"
        case nil: return "Источник недоступен"
        }
    }

    var cardSummary: String? {
        let candidates: [String]
        if kind == "approval" { candidates = [body] }
        else if kind == "question" {
            candidates = (question?.questions.map(\.question) ?? []) + [title, body]
        } else if kind == "alert" {
            // Тревога: суть лежит в теле, а не в заголовке (владелец 19.11.2026:
            // пункт Входящих показывает «что случилось / что делать»).
            candidates = [body, title]
        } else { candidates = [title, body] }
        let boilerplate: Set<String> = [
            cardTitle, "Нужно решение", "Вопрос", "Согласование", "Согласовать план работы",
            "Согласовать изменение плана", "Требуется уточнение задачи",
            "Нужно ваше решение для продолжения работы", "Агент ждёт ваших данных или решения",
            "Работа остановлена — нужно ваше участие",
            // Подзаголовки разбора тревоги: это не суть, а рубрики.
            "Что случилось", "Что делать", "Причина", "Что сломано", "Что не работает"
        ]
        let context = context_title.map(Self.previewLine)
        for candidate in candidates {
            for line in candidate.split(whereSeparator: \.isNewline) {
                let text = Self.previewLine(String(line))
                guard !text.isEmpty, text != context, !boilerplate.contains(text) else { continue }
                guard text.count > 160 else { return text }
                let prefix = String(text.prefix(159))
                let boundary = prefix.lastIndex(where: \.isWhitespace) ?? prefix.endIndex
                return String(prefix[..<boundary]) + "…"
            }
        }
        return nil
    }

    private static func previewLine(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\[([^\]]+)\]\([^\)]+\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: #"^\s*[#>]+\s*"#, with: "", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var actionTitle: String {
        switch action {
        case .answer:
            let count = question?.questions.count ?? 1
            let last = count % 10
            let word = (11...14).contains(count % 100) ? "вопросов" :
                last == 1 ? "вопрос" : (2...4).contains(last) ? "вопроса" : "вопросов"
            return count == 1 ? "Ответить" : "Ответить на \(count) \(word)"
        case .chat: return "Открыть чат"
        case .plannotator: return "Открыть письмо"
        case .link: return "Открыть тред"
        case .task:
            return kind == "approval" ? "Рассмотреть план" :
                kind == "question" ? "Ответить в задаче" :
                (kind == "decision" || kind == "blocked") ? "Разобрать блокировку" :
                kind == "alert" ? "Открыть карточку" : "Открыть задачу"
        case nil: return "Обращение недоступно"
        }
    }
}

/// Правила «Входящих»: сколько живёт вопрос и как подписывается время.
///
/// Чистая логика без SwiftUI — проверяется на хосте (`Tools/test_attention_inbox.py`).
enum AttentionInboxPolicy {
    /// Потолок ожидания вопроса (владелец 15.11.2026: «поставь потолок, что
    /// вопрос может висеть часик максимум, потом он без ответа и на этом всё»).
    /// Час — для вопроса; согласования и решения по блокировке живут, пока
    /// задача заблокирована.
    static let questionLimit: TimeInterval = 60 * 60

    /// Истёк ли вопрос: висел час без ответа — из «Входящих» уходит.
    static func isExpired(kind: String, createdAt: Date?, now: Date) -> Bool {
        guard kind == "question", let createdAt else { return false }
        return now.timeIntervalSince(createdAt) >= questionLimit
    }

    /// Строка времени как в почте: «14:32» — сегодня, «вчера» — вчера,
    /// «12 нояб.» — в этом году, «12 нояб. 2025» — раньше. Месяцы подписаны
    /// по-русски вручную, без локали: подпись не должна зависеть от настроек
    /// телефона и от часового пояса в тестах.
    static func dateLine(createdAt: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = calendar.dateComponents([.hour, .minute], from: createdAt)
        let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        if calendar.isDate(createdAt, inSameDayAs: now) { return clock }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(createdAt, inSameDayAs: yesterday) { return "вчера, " + clock }
        let day = calendar.component(.day, from: createdAt)
        let month = calendar.component(.month, from: createdAt)
        let name = monthNames[max(0, min(11, month - 1))]
        let sameYear = calendar.component(.year, from: createdAt) == calendar.component(.year, from: now)
        return sameYear ? "\(day) \(name)" : "\(day) \(name) \(calendar.component(.year, from: createdAt))"
    }

    static let monthNames = ["янв.", "февр.", "мар.", "апр.", "мая", "июн.",
                             "июл.", "авг.", "сент.", "окт.", "нояб.", "дек."]

    /// Новое обращение — то, которое владелец ещё не нажимал. Отличается от
    /// «прочитанного» жирным и точкой, как непрочитанное письмо.
    static func isNew(_ id: String, seen: Set<String>) -> Bool { !seen.contains(id) }

    /// Владелец открыл «Входящие» и посмотрел список (20.11.2026): всё, что на
    /// экране, перестаёт быть новым. Красное число так не копится само.
    /// `limit` — как у хранилища: старые отметки вытесняются, новые остаются.
    static func seenAfterViewing(_ tickets: [ApiAttentionTicket], seen: Set<String>, limit: Int) -> Set<String> {
        let all = seen.union(tickets.map(\.seenKey))
        guard all.count > limit else { return all }
        let shown = Set(tickets.map(\.seenKey))
        let rest = Array(all.subtracting(shown))
        return shown.union(rest.suffix(max(0, limit - shown.count)))
    }

    /// Сколько обращений ещё не нажато — это и есть красное число на вкладке.
    static func unreadCount(_ tickets: [ApiAttentionTicket], seen: Set<String>) -> Int {
        tickets.reduce(0) { $0 + (seen.contains($1.seenKey) ? 0 : 1) }
    }
}

/// Stable sections for the inbox; titles appear once above their requests.
struct AttentionTicketSection: Identifiable {
    let title: String
    var tickets: [ApiAttentionTicket]
    var id: String { title }
    var symbol: String {
        switch tickets.first?.kind {
        case "question": "questionmark.bubble"
        case "approval": "checkmark.shield"
        case "blocked": "pause.circle"
        case "thread": "envelope"
        default: "exclamationmark.triangle"
        }
    }

    static func grouping(_ tickets: [ApiAttentionTicket]) -> [Self] {
        var sections: [Self] = []
        for ticket in tickets {
            if let index = sections.firstIndex(where: { $0.title == ticket.cardTitle }) {
                sections[index].tickets.append(ticket)
            } else {
                sections.append(Self(title: ticket.cardTitle, tickets: [ticket]))
            }
        }
        return sections
    }
}
