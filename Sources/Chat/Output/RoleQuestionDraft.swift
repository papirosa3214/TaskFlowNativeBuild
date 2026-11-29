import Combine
import Foundation

/// Черновик ответа на вопрос роли — постранично (владелец 29.11.2026).
///
/// Зачем отдельный объект, а не `@State` во вью: строку ленты SwiftUI
/// пересоздаёт при каждой перерисовке списка, и введённый текст пропадал
/// («пишу, тыкаю рядом — пусто»). Черновик живёт здесь, вью только читает и
/// пишет. Пересоздание строки больше ничего не стирает.
///
/// Вопросы показываются страницами: один вопрос — одна страница. Ответил —
/// страница сама перелистывается. Ответ на сервер уходит один раз, когда
/// отвечены все страницы: сервер закрывает вопрос целиком (`answerQuestionRow`
/// ставит `status='answered'`), второй отправки не будет.
///
/// Логика без SwiftUI — проверяется `Tools/test_role_question_draft.py` на
/// macOS, без симулятора.
public final class RoleQuestionDraft: ObservableObject {
    /// Выбранные варианты по номеру вопроса.
    @Published public private(set) var selected: [Int: Set<String>] = [:]
    /// Свой вариант по номеру вопроса.
    @Published public private(set) var custom: [Int: String] = [:]
    /// Заметка для роли — общая на всю карточку.
    @Published public var note: String = ""
    /// Текущая страница: номер вопроса.
    @Published public private(set) var page: Int = 0
    /// Ответ ушёл: карточка больше не даёт отвечать.
    @Published public private(set) var submitted = false
    /// Сколько вопросов — столько страниц.
    @Published public private(set) var pageCount: Int

    public init(pageCount: Int) {
        self.pageCount = max(pageCount, 0)
    }

    // MARK: - Черновики по вопросу

    /// Один черновик на вопрос: строка ленты пересоздаётся, ответ — нет.
    private static var cache: [String: RoleQuestionDraft] = [:]
    private static let cacheLimit = 50

    public static func shared(for question: ChatQuestion) -> RoleQuestionDraft {
        if let existing = cache[question.id] {
            existing.syncPageCount(question.questions.count)
            return existing
        }
        let draft = RoleQuestionDraft(pageCount: question.questions.count)
        if cache.count >= cacheLimit {
            cache.removeAll()
        }
        cache[question.id] = draft
        return draft
    }

    public static func forget(questionID: String) {
        cache.removeValue(forKey: questionID)
    }

    /// Структура карточки могла прийти позже или измениться: страниц ровно
    /// столько, сколько вопросов, текущая не выходит за границы.
    public func syncPageCount(_ count: Int) {
        pageCount = max(count, 0)
        if pageCount == 0 {
            page = 0
        } else if page >= pageCount {
            page = pageCount - 1
        }
    }

    // MARK: - Ответы

    /// Отвечен ли вопрос на странице: выбран вариант или написан свой.
    public func isAnswered(_ index: Int) -> Bool {
        if !(selected[index] ?? []).isEmpty { return true }
        return !(custom[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Отвечены все страницы — можно отправлять.
    public var canSend: Bool {
        pageCount > 0 && (0..<pageCount).allSatisfy(isAnswered)
    }

    /// Сколько вопросов ещё без ответа.
    public var unansweredCount: Int {
        (0..<pageCount).filter { !isAnswered($0) }.count
    }

    /// Что мешает отправить — подсказка вместо неактивной кнопки без
    /// объяснения (владелец 29.11.2026: «кнопка не активна, и не понять
    /// почему»).
    public var sendHint: String? {
        guard pageCount > 0 else { return "В карточке нет вопросов" }
        guard !canSend else { return nil }
        return unansweredCount == 1 ? "Остался один вопрос без ответа"
                                    : "Без ответа вопросов: \(unansweredCount)"
    }

    public func select(index: Int, label: String, multi: Bool) {
        guard index >= 0, index < pageCount else { return }
        var picked = selected[index] ?? []
        if multi {
            if picked.contains(label) { picked.remove(label) } else { picked.insert(label) }
        } else {
            picked = picked == [label] ? [] : [label]
        }
        selected[index] = picked
    }

    public func isSelected(index: Int, label: String) -> Bool {
        selected[index]?.contains(label) == true
    }

    public func setCustom(index: Int, text: String) {
        guard index >= 0, index < pageCount else { return }
        custom[index] = text
    }

    public func customText(index: Int) -> String {
        custom[index] ?? ""
    }

    // MARK: - Страницы

    public var isLastPage: Bool { pageCount == 0 || page >= pageCount - 1 }

    /// Перелистнуть дальше. Возвращает `true`, если страница сменилась.
    @discardableResult
    public func next() -> Bool {
        guard page + 1 < pageCount else { return false }
        page += 1
        return true
    }

    public func previous() {
        guard page > 0 else { return }
        page -= 1
    }

    /// Ответил на текущей странице — листаем дальше (как «странички» в ответе
    /// владельца): оставаться на отвеченном вопросе незачем.
    public func advanceIfAnswered() {
        guard isAnswered(page) else { return }
        next()
    }

    // MARK: - Отправка

    /// Один ответ: вариант или свой текст.
    public struct Entry: Equatable {
        public let questionIndex: Int
        public let selected: [String]
        public let custom: String?

        public init(questionIndex: Int, selected: [String], custom: String?) {
            self.questionIndex = questionIndex
            self.selected = selected
            self.custom = custom
        }
    }

    /// Полный ответ по всем страницам — ровно то, что ждёт сервер.
    public func entries() -> [Entry] {
        (0..<pageCount).map { index in
            let own = (custom[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Entry(questionIndex: index,
                         selected: (selected[index] ?? []).sorted(),
                         custom: own.isEmpty ? nil : own)
        }
    }

    /// Заметка для роли без пробелов по краям; пустая — `nil`.
    public var trimmedNote: String? {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    public func markSubmitted() {
        submitted = true
    }
}
