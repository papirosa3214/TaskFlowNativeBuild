import Foundation

/// Кому адресован комментарий карточки — исполнителю этапа (владелец,
/// 19.11.2026: чатов задач больше нет, связь с исполнителем идёт лентой).
/// Сервер по `addressee` вставляет комментарий в текущий ход роли, а если она
/// не работает — будит её этим комментарием.
public struct CardCommentTarget: Equatable, Sendable {
    public let roleKey: String
    public let roleTitle: String?
    /// Шаг карточки: сервер сверяет его с карточкой и адресует точнее.
    public let subtaskID: String?

    public init(roleKey: String, roleTitle: String? = nil, subtaskID: String? = nil) {
        self.roleKey = roleKey
        self.roleTitle = roleTitle
        self.subtaskID = subtaskID
    }

    /// Цель адресации или nil, если роли нет: комментировать «никуда» нельзя.
    public static func make(roleKey: String?, roleTitle: String? = nil, subtaskID: String? = nil) -> CardCommentTarget? {
        guard let role = normalized(roleKey) else { return nil }
        return CardCommentTarget(roleKey: role, roleTitle: normalized(roleTitle), subtaskID: normalized(subtaskID))
    }

    public static func normalized(_ value: String?) -> String? {
        guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// Этап плана глазами выбора адресата.
public struct CardCommentStage: Equatable, Sendable {
    public let slotKey: String
    public let roleKey: String?
    public let roleTitle: String?
    public let subtaskID: String?

    public init(slotKey: String, roleKey: String?, roleTitle: String? = nil, subtaskID: String? = nil) {
        self.slotKey = slotKey
        self.roleKey = roleKey
        self.roleTitle = roleTitle
        self.subtaskID = subtaskID
    }

    public var target: CardCommentTarget? {
        CardCommentTarget.make(roleKey: roleKey, roleTitle: roleTitle, subtaskID: subtaskID)
    }
}

/// Выбор адресата по этапам карточки. Чистая логика — проверяется стендом.
public enum CardCommentAddressing {

    /// Этапы, которым можно писать: только с ролью.
    public static func addressable(_ stages: [CardCommentStage]) -> [CardCommentStage] {
        stages.filter { $0.target != nil }
    }

    /// Адресат «Координации»: выбранный этап, иначе текущий. Если этапов
    /// несколько и ни один не выбран — адресата нет: молча писать первой роли
    /// нельзя, владелец должен указать, кому.
    public static func target(
        stages: [CardCommentStage],
        currentSlot: String?,
        chosenSlot: String?
    ) -> CardCommentTarget? {
        let usable = addressable(stages)
        if let chosenSlot, let hit = usable.first(where: { $0.slotKey == chosenSlot }) {
            return hit.target
        }
        if let currentSlot, let hit = usable.first(where: { $0.slotKey == currentSlot }) {
            return hit.target
        }
        return usable.count == 1 ? usable[0].target : nil
    }

    /// Нужен ли явный выбор: писать можно нескольким этапам, а текущий
    /// не задан или не адресуется.
    public static func needsChoice(stages: [CardCommentStage], currentSlot: String?, chosenSlot: String?) -> Bool {
        let usable = addressable(stages)
        guard usable.count > 1 else { return false }
        if let chosenSlot, usable.contains(where: { $0.slotKey == chosenSlot }) { return false }
        if let currentSlot, usable.contains(where: { $0.slotKey == currentSlot }) { return false }
        return true
    }
}

/// Готовый комментарий карточки исполнителю: текст и адресат.
/// Тело запроса `POST /api/tasks/:id/comments` собирается здесь, чтобы
/// экраны не повторяли правила.
public struct CardCommentDraft: Equatable, Sendable {
    public let text: String
    public let addressee: CardCommentTarget

    public init?(text: String, addressee: CardCommentTarget?) {
        guard let body = CardCommentTarget.normalized(text), let addressee else { return nil }
        self.text = body
        self.addressee = addressee
    }

    /// Сервер принимает `addressee` (роль), `subtask_id` (шаг) и текст.
    public var body: [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "text": .string(text),
            "addressee": .string(addressee.roleKey),
        ]
        if let subtask = addressee.subtaskID { fields["subtask_id"] = .string(subtask) }
        return fields
    }
}
