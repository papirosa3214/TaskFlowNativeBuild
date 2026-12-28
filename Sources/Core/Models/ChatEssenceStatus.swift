import Foundation

/// Точный серверный снимок; неизвестные состояния не выдаём за успешную сборку.
public struct ChatEssencePanel: Decodable, Sendable {
    public let roles: [ChatEssenceRoleStatus]
}

public struct ChatEssenceRoleStatus: Decodable, Identifiable, Sendable {
    public let role: String
    public let name: String
    public let status: String
    public let model: String
    public let lastAttemptAt: String?
    public let lastAttemptModel: String?
    public let lastSuccessAt: String?
    public let error: String?
    public let pendingMessages: Int
    public let minMessages: Int
    public let cooldownMinutes: Double
    public let waitingReason: String
    public let entries: Int
    public let synced: Int
    public let prompt: String

    public var id: String { role }
    public var statusTitle: String {
        switch status {
        case "working": "Собирается"
        case "waiting": "Ожидает следующей сборки"
        case "error": "Ошибка"
        case "disabled": "Отключён"
        default: "Нет подтверждённой попытки"
        }
    }

    public var waitingTitle: String {
        switch waitingReason {
        case "messages": "Ждёт новых сообщений"
        case "cooldown": "Пауза между запусками"
        case "next_turn": "Пора собрать; ожидает конца следующего хода"
        default: "Причина ожидания не определена"
        }
    }

    public var errorTitle: String? {
        switch error {
        case nil: nil
        case "rate_limit": "Лимит запросов модели"
        case "unavailable": "Модель недоступна"
        case "timeout": "Модель не ответила вовремя"
        case "empty_answer": "Модель не вернула тезисы"
        case "journal_write": "Не удалось записать тезисы"
        case "interrupted": "Попытка прервана перезапуском"
        default: "Ошибка сборки"
        }
    }

    public enum CodingKeys: String, CodingKey {
        case role, name, status, model, error, entries, synced, prompt
        case lastAttemptAt = "last_attempt_at"
        case lastAttemptModel = "last_attempt_model"
        case lastSuccessAt = "last_success_at"
        case pendingMessages = "pending_messages"
        case minMessages = "min_messages"
        case cooldownMinutes = "cooldown_minutes"
        case waitingReason = "waiting_reason"
    }
}
