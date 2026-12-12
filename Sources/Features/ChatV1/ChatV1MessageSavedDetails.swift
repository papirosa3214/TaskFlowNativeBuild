import Foundation

/// Вид сохранённой строки по её же полям: чем строка является в ленте.
///
/// Порядок проверок: карточка обращения, чип памяти, метка новой сессии,
/// служебная строка, обычная реплика.
enum ChatV1SavedRowKind: Equatable, Sendable {
    /// Обращение роли к роли: строка целиком заменяется карточкой.
    case coordination
    /// Тихий чип наблюдателя памяти вместо пузыря ответа.
    case memoryUpdate
    /// Разделитель «новая сессия».
    case sessionMarker
    /// Ответ служебной подсказки сторожа — тихая строка без пузыря.
    case serviceTurn
    /// Обычная реплика: пузырь ответа со своей работой и подписью.
    case message

    static func kind(of row: RoleChatMessage) -> ChatV1SavedRowKind {
        if row.coordination != nil { return .coordination }
        if row.memoryUpdate != nil { return .memoryUpdate }
        if row.isSessionMarker { return .sessionMarker }
        if row.serviceTurn != nil { return .serviceTurn }
        return .message
    }
}

/// Поля сохранённой строки, которые сервер уже положил в её JSON.
///
/// Разметку здесь никто не собирает («тонкий клиент без нагрева»): это чтение
/// готовых полей моделями `Sources/Core/Models/RoleChat.swift`.
/// Конверта `blocks_v1` адаптер не касается: ядро v1 хранит блоки,
/// `ChatV1MessageRow` рисует текст, а эти поля только
/// добавляют вид вокруг него: карточку обращения, чип памяти, служебную
/// строку, карточку сдачи, полосу работы, расход и подпись «кто ответил,
/// сколько думал».
///
/// Одна `RoleChatMessage` на сохранённую строку ленты: «Как шла работа» и
/// подпись ответа читают её готовые поля.
struct ChatV1MessageSavedDetails: Sendable {
    /// Серверная строка целиком — только из сохранённого JSON.
    let row: RoleChatMessage

    var coordination: RoleChatCoordination? { row.coordination }
    var memoryUpdate: RoleChatMemoryUpdate? { row.memoryUpdate }
    var serviceTurn: String? { row.serviceTurn }
    var handoff: RoleChatHandoff? { row.handoff }
    /// Обзор хода из готового поля `turn_review`.
    var turnReview: RoleChatTurnReview? { row.turnReview }
    /// Вид плашки «как шла работа» и кнопки навыка: считается по полям
    /// обзора, без разбора текста и без сети.
    var turnReviewPresentation: ChatV1TurnReviewPresentation? {
        row.turnReview.map(ChatV1TurnReviewPresentation.init(review:))
    }
    var steps: RoleChatSteps? { row.steps }
    var replyToMessageID: String? { row.replyToMessageID }
    var replyToSenderName: String? { row.replyToSenderName }

    var kind: ChatV1SavedRowKind { ChatV1SavedRowKind.kind(of: row) }

    /// Ничего сверх живого текста: строка рисуется как раньше, без обвязки.
    /// Подпись автора (`from_user_name`) — тоже обвязка: без неё у ответа роли
    /// нет строки «кто ответил, сколько думал».
    var isEmpty: Bool {
        coordination == nil
            && memoryUpdate == nil
            && !row.isSessionMarker
            && serviceTurn == nil
            && handoff == nil
            && steps == nil
            && turnReview == nil
            && replyToMessageID == nil
            && row.fromUserName == nil
    }

    /// Разбор сохранённого JSON строки.
    ///
    /// Черновик сюда не попадает: у него своя форма (`blocks_v1` без полей
    /// серверной строки). Нераспознанная строка даёт `nil` — вид ленты при
    /// этом прежний, ошибка чтения метаданных не роняет ленту.
    static func decode(from payload: Data) -> ChatV1MessageSavedDetails? {
        guard let row = try? JSONDecoder().decode(RoleChatMessage.self, from: payload) else {
            return nil
        }
        let details = ChatV1MessageSavedDetails(row: row)
        return details.isEmpty ? nil : details
    }

    /// Длительность хода: меньше минуты — секунды.
    static func turnDuration(_ ms: Int) -> String {
        let seconds = max(1, ms / 1000)
        return seconds < 60 ? "\(seconds) с" : "\(seconds / 60) мин \(seconds % 60) с"
    }
}

/// Что из обзора хода (`turn_review`) показывать под ответом роли.
///
/// Решение о виде — здесь, а не в строке ленты: оно читается готовыми
/// полями сервера, поэтому проверяется стендом без SwiftUI и без симулятора.
/// Плашка «как шла работа» — только когда у хода были трудности; кнопка
/// навыка — только у кандидата, который ещё не записан.
struct ChatV1TurnReviewPresentation: Equatable, Sendable {
    let review: RoleChatTurnReview

    init(review: RoleChatTurnReview) {
        self.review = review
    }

    /// Плашка под ответом: есть ли что раскрывать.
    var showsDifficulties: Bool { !review.difficulties.isEmpty }

    /// Кнопка «Записать как навык»: ход — кандидат и навык ещё не записан.
    var showsSkillButton: Bool { review.skillCandidate && savedSkillName == nil }

    /// Имя записанного навыка; пустое значение сервера — не имя.
    var savedSkillName: String? {
        let trimmed = review.skillSaved?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Подпись плашки: «Как шла работа · 7 действий · 2 ошибки».
    /// Нулевые части не печатаются: «0 ошибок» ничего не сообщает.
    var summary: String {
        var parts = ["Как шла работа"]
        if review.actions > 0 {
            parts.append("\(review.actions) " + ChatV1WorkSummary.plural(review.actions, one: "действие", few: "действия", many: "действий"))
        }
        if review.errors > 0 {
            parts.append("\(review.errors) " + ChatV1WorkSummary.plural(review.errors, one: "ошибка", few: "ошибки", many: "ошибок"))
        }
        return parts.joined(separator: " · ")
    }
}

/// Правила показа общего раскрытия под готовым ответом.
enum ChatV1WorkSummary {
    /// Русская форма числа по правилам 1 / 2-4 / 5+.
    static func plural(_ n: Int, one: String, few: String, many: String) -> String {
        let mod10 = abs(n) % 10, mod100 = abs(n) % 100
        if mod10 == 1 && mod100 != 11 { return one }
        if (2...4).contains(mod10) && !(12...14).contains(mod100) { return few }
        return many
    }

    static func showsDisclosure(itemCount: Int, hasDifficulties: Bool, hasRequests: Bool = false) -> Bool {
        itemCount > 0 || hasDifficulties || hasRequests
    }

    static func title(reviewSummary: String?, actions: Int) -> String {
        if let reviewSummary { return reviewSummary }
        guard actions > 0 else { return "Как шла работа" }
        return "Как шла работа · \(actions) \(Self.plural(actions, one: "действие", few: "действия", many: "действий"))"
    }
}
