import Foundation

/// Витрина карточки задачи и её ленты — одни правила вида, без SwiftUI.
///
/// Зачем отдельно (владелец 19.11.2026): «ждёт ответа владельца», подпись
/// адресного комментария «X → Y» и цитата ответа — это выбор того, что
/// показать, а не рисование. Экраны берут готовые строки, а тесты проверяют
/// их на маке без симулятора (`Tests/TaskCardFeedPresentationTests.swift`,
/// стенд `Tools/test_task_card_feed.py`).
public enum TaskOwnerQuestion {
    /// Подпись статуса. Это НЕ «заблокировано»: роль задала вопрос и стоит,
    /// работа не сломалась. Значок и цвет — `TFAwaitingOwnerTag`.
    public static let statusText = "ждёт ответа"

    /// Показывать ли статус: только у живой карточки и только когда сервер
    /// сам так сказал (`awaiting_owner`). Завершённая задача вопроса не ждёт.
    public static func showsStatus(_ task: ApiTask) -> Bool {
        task.awaitingOwner && task.status == .active
    }

    /// Текст вопроса рядом со статусом. Пустой/пробельный — не показываем.
    public static func question(_ task: ApiTask) -> String? {
        guard showsStatus(task) else { return nil }
        guard let text = task.clarificationQuestion?
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// Подписи ленты комментариев карточки.
public enum TaskFeedAuthor {
    /// «X → Y» — адресный комментарий роли к роли (кто спросил кого);
    /// у обычного комментария просто «X». Адресат — имя, иначе роль, иначе
    /// «роли»; комментарий, адресованный самому себе, стрелки не получает.
    public static func line(_ comment: ApiComment) -> String {
        let author = displayName(comment.userName, fallback: "Система")
        guard let addressee = addresseeName(comment), comment.addresseeId != comment.userId else {
            return author
        }
        return author + " → " + addressee
    }

    /// Имя адресата, если комментарий адресный: имя пользователя, иначе роль.
    public static func addresseeName(_ comment: ApiComment) -> String? {
        guard comment.addresseeId != nil else { return nil }
        for candidate in [comment.addresseeName, comment.addresseeRole] {
            if let text = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                return text
            }
        }
        return "роли"
    }

    /// Короткая выжимка текста для цитаты: первая непустая строка, не длиннее
    /// 140 знаков. Пустой текст (только вложение) даёт nil — цитата скажет
    /// «В ответ на сообщение».
    public static func excerpt(_ text: String) -> String? {
        let line = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        guard let line else { return nil }
        return line.count > 140 ? String(line.prefix(140)) + "…" : line
    }

    /// Цитата ответа — тот же вид, что в чате (`RoleChatRoomScreen`, `ChatV1`):
    /// «В ответ на: …». `nil` — комментарий не ответ и цитаты нет.
    public static func replyQuote(_ comment: ApiComment, in comments: [ApiComment]) -> String? {
        guard let replyToId = comment.replyToId else { return nil }
        let target = comments.first { $0.id == replyToId }
        let excerpt = target.flatMap { excerpt($0.text) }
        var quote = "В ответ на: " + (excerpt ?? "сообщение")
        if let sender = target?.userName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !sender.isEmpty {
            quote += " · " + sender
        }
        return quote
    }

    private static func displayName(_ value: String?, fallback: String) -> String {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return fallback
        }
        return text
    }
}

/// Статус слияния карточки как у pull request (владелец 20.11.2026): значения
/// сервера `merge_status`. Тексты и значки живут здесь — их проверяет стенд без
/// симулятора; цвета подбирает `TFMergeStatusTag`.
public enum TaskMergeStatus: String, Equatable {
    case merging, merged, problem

    public init?(serverValue: String?) {
        guard let serverValue, let value = TaskMergeStatus(rawValue: serverValue) else { return nil }
        self = value
    }

    public var text: String {
        switch self {
        case .merging: "Сливается"
        case .merged: "Влито в main"
        case .problem: "Слияние не прошло"
        }
    }

    public var icon: String {
        switch self {
        case .merging: "arrow.triangle.pull"
        case .merged: "arrow.triangle.merge"
        case .problem: "exclamationmark.triangle"
        }
    }
}
