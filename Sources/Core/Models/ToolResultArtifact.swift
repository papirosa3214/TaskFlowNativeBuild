import Foundation

/// Полный вывод инструмента, сохранённый сервером артефактом (MAK-160).
///
/// Зачем: у сервера есть предел одного результата. Если вывод больше предела,
/// роль получает в контекст сводку, а полный текст остаётся артефактом и
/// читается по `GET /api/tool-results/:id`. Сводка называет идентификатор —
/// 24 hex-символа после слова «артефакт», — и он единственный признак того,
/// что у шага есть что показать сверх ленты. Нет ссылки в тексте — нет и
/// действия «Полный вывод».
enum ToolResultArtifact {

    /// Идентификатор артефакта из текста шага/результата; `nil` — ссылки нет.
    ///
    /// Разбор терпим к обёрткам серверной сводки: «артефакт 4f3c…»,
    /// «артефакт `4f3c…`», «Артефакт: 4f3c…». Хвост из 24 hex-символов
    /// обязан быть целым: 23 или 25 символов — не идентификатор, иначе от
    /// длинного hex-хвоста в логе отрезался бы ложный кусок.
    static func id(in text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        let ns = text as NSString
        let matches = pattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let match = matches.first, match.numberOfRanges > 1 else { return nil }
        let raw = ns.substring(with: match.range(at: 1))
        return raw.lowercased()
    }

    /// Идентификатор из шага: сначала ответ инструмента (`output`), затем
    /// сводка шага (`detail`). Правило одно на все места показа шага, чтобы
    /// кнопка «Полный вывод» появлялась и пропадала одинаково.
    static func id(output: String?, detail: String?) -> String? {
        id(in: output) ?? id(in: detail)
    }

    /// «артефакт», до десяти любых символов, ровно 24 hex-символа, и после —
    /// не hex. Регистр слова не важен: сервер пишет «артефакт», роль в
    /// пересказе может написать «Артефакт».
    private static let pattern: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(
            pattern: "артефакт[^0-9A-Fa-f]{0,10}([0-9A-Fa-f]{24})(?![0-9A-Fa-f])",
            options: [.caseInsensitive]
        )
    }()
}

/// Кусок полного вывода — ответ `GET /api/tool-results/:id`.
///
/// Смещения и число символов — серверные: он считает длину строки в своих
/// единицах (UTF-16), и `String.count` в Swift с ними на эмодзи не совпадает.
/// Поэтому клиент нигде не пересчитывает смещения сам, а везде берёт
/// `offset`/`next_offset` из ответа.
struct ToolResultChunk: Decodable, Sendable, Equatable {
    let id: String
    /// Инструмент, чей вывод сохранён; сервер может не знать (`null`).
    let tool: String?
    /// Действие инструмента (например, `bash`); может отсутствовать.
    let operation: String?
    /// Сколько символов во всём выводе.
    let chars: Int
    /// С какого символа начинается этот кусок (серверный ответ, не запрос).
    let offset: Int
    let text: String
    /// С чего читать дальше; `null` — текст кончился.
    let nextOffset: Int?

    enum CodingKeys: String, CodingKey {
        case id, tool, operation, chars, offset, text
        case nextOffset = "next_offset"
    }
}

/// Уже прочитанные куски одного артефакта.
///
/// Кусок принимается только как продолжение прочитанного: тот же артефакт и
/// ожидаемое смещение. Иначе (повторный ответ, гонка двух нажатий «Показать
/// ещё») текст задвоился бы, а смещение уехало бы вперёд — и середина вывода
/// потерялась бы без следа.
struct ToolResultArtifactText: Equatable {
    let id: String
    private(set) var text = ""
    /// Всего символов в артефакте; 0 — ещё не знаем.
    private(set) var totalChars = 0
    /// С чего читать следующий кусок; `nil` — прочитано до конца.
    private(set) var nextOffset: Int? = 0

    init(id: String) {
        self.id = id
    }

    var isComplete: Bool {
        nextOffset == nil
    }

    /// Сколько символов вывода уже на экране: следующее смещение, а в конце —
    /// весь текст.
    var loadedChars: Int {
        nextOffset ?? totalChars
    }

    /// Какие символы вывода уже видны — от первого до прочитанного, в
    /// серверных символах и с единицы. `nil` — считать нечего. Подпись
    /// «символы 1–20 000 из 802 000» собирает вид: число с разрядами — дело
    /// показа, а не модели.
    var loadedRange: ClosedRange<Int>? {
        guard totalChars > 0 else { return nil }
        return 1...min(max(loadedChars, 0), totalChars)
    }

    /// Дописать кусок. `true` — текст изменился.
    @discardableResult
    mutating func append(_ chunk: ToolResultChunk) -> Bool {
        guard chunk.id == id, let expected = nextOffset, chunk.offset == expected else { return false }
        text += chunk.text
        totalChars = chunk.chars
        nextOffset = chunk.nextOffset
        return true
    }
}
