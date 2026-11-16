import Foundation

/// Решение по одному событию v1: применить, отложить в буфер, молча
/// проигнорировать или запросить снимок истории. Только решение, без
/// собственного состояния.
public enum MessageEventGateDecisionV1: Equatable, Sendable {
    case ignore
    case apply
    case buffer
    case requestSnapshot
}

/// Чистая проверка порядка событий одного сообщения v1. Гейт не хранит
/// состояние, не буферизует, не ходит в сеть и не ведёт собственный кэш:
/// вызывающий передаёт последнюю применённую позицию, окно event_id и
/// терминальность. Ревизии отдельных блоков и содержимое сообщения
/// проверяет редуктор, а не гейт.
public enum MessageEventGateV1 {
    /// Верхняя граница целого, безопасного в JavaScript.
    public static let maxSafeInteger = 9_007_199_254_740_991

    public static func evaluate(
        _ event: MessageEventV1,
        conversationID: String,
        messageID: String,
        lastSequence: Int,
        seenEventSequences: [String: Int],
        isTerminal: Bool,
        requiresSnapshot: Bool
    ) -> MessageEventGateDecisionV1 {
        // 1. Событие другого разговора или сообщения состояние не меняет.
        guard event.conversationID == conversationID,
              event.messageID == messageID
        else { return .ignore }

        // 2. Терминальное сообщение и режим восстановления заморожены:
        // поздние или новые события не применяются.
        if requiresSnapshot || isTerminal { return .ignore }

        // 3. Generic-инициализатор конверта может создать невалидный
        // envelope, поэтому числа и версия проверяются здесь, а не только
        // в JSON-декодере.
        guard event.schemaVersion == 1,
              lastSequence >= 0, lastSequence <= maxSafeInteger,
              event.seq >= 1, event.seq <= maxSafeInteger,
              event.messageRevision >= 1, event.messageRevision <= maxSafeInteger,
              !event.eventID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return .requestSnapshot }

        // 4. Окно event_id: тот же ID с той же позицией — повтор;
        // тот же ID с другой позицией — нарушение контракта.
        if let seenSequence = seenEventSequences[event.eventID] {
            return seenSequence == event.seq ? .ignore : .requestSnapshot
        }

        // 5. Позиция уже применена (или позади): даже новый event_id
        // не применяется повторно.
        if event.seq <= lastSequence { return .ignore }

        // 6. Точный следующий шаг. Оба числа проверены выше, поэтому
        // lastSequence + 1 не переполняется.
        if event.seq == lastSequence + 1 { return .apply }

        // 7. Дыра в последовательности: событие ждёт воспроизведения.
        return .buffer
    }
}
