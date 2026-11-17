import Foundation

/// Итог вставки в буфер событий одного сообщения.
public enum MessageEventBufferInsertResultV1: Equatable, Sendable {
    /// Событие сохранено.
    case inserted
    /// Тот же `seq` и тот же `event_id` уже в буфере; payload не заменяется.
    case duplicate
    /// Тот же `seq` с другим `event_id` или тот же `event_id` с другим `seq`.
    case conflict
    /// Буфер заполнен; состояние не изменилось.
    case overflow
    /// Событие не прошло проверку конверта; состояние не изменилось.
    case invalid
}

/// Буфер уже декодированных событий одного сообщения до закрытия seq-дыры.
/// Только хранение: без редукции, таймеров, сети и Markdown. Проверку
/// `conversationID`/`messageID` выполняет вызывающий код.
///
/// Хранятся только удерживаемые элементы: ни полной истории, ни массива
/// до `seq`. Близкая к максимуму JS-safe последовательность не выделяет
/// памяти пропорционально номеру.
public struct MessageEventBufferV1: Equatable, Sendable {
    /// Максимальный безопасный целочисленный `seq` (JS `Number.MAX_SAFE_INTEGER`).
    private static let maxSafeSequence = 9_007_199_254_740_991

    private static let capacityRange = 1...32

    public let capacity: Int

    private var eventsBySequence: [Int: MessageEventV1]
    private var sequenceByEventID: [String: Int]

    public init(capacity: Int = 32) {
        self.capacity = min(max(capacity, Self.capacityRange.lowerBound),
                            Self.capacityRange.upperBound)
        self.eventsBySequence = [:]
        self.sequenceByEventID = [:]
    }

    /// Число удерживаемых событий.
    public var count: Int { eventsBySequence.count }

    /// Номера удерживаемых событий по возрастанию.
    public var sequences: [Int] { eventsBySequence.keys.sorted() }

    /// Проверяет и сохраняет событие. Никогда не заменяет уже удержанное:
    /// дубликат и конфликт возвращаются до проверки ёмкости.
    @discardableResult
    public mutating func insert(_ event: MessageEventV1) -> MessageEventBufferInsertResultV1 {
        guard Self.isValid(event) else { return .invalid }

        if let held = eventsBySequence[event.seq] {
            return held.eventID == event.eventID ? .duplicate : .conflict
        }
        if sequenceByEventID[event.eventID] != nil {
            return .conflict
        }
        guard eventsBySequence.count < capacity else { return .overflow }

        eventsBySequence[event.seq] = event
        sequenceByEventID[event.eventID] = event.seq
        return .inserted
    }

    /// Извлекает и удаляет событие ровно с этим `seq`. Соседние события
    /// остаются в буфере; ничего не применяется автоматически.
    public mutating func pop(sequence: Int) -> MessageEventV1? {
        guard let removed = eventsBySequence.removeValue(forKey: sequence) else {
            return nil
        }
        // Один `event_id` принадлежит одному `seq`, проверено при вставке.
        sequenceByEventID.removeValue(forKey: removed.eventID)
        return removed
    }

    /// Событие, удерживаемое ровно с этим `seq`, без извлечения.
    public func event(sequence: Int) -> MessageEventV1? {
        eventsBySequence[sequence]
    }

    /// Удерживаемая позиция события с этим `event_id`, если оно в буфере.
    public func sequence(forEventID eventID: String) -> Int? {
        sequenceByEventID[eventID]
    }

    /// Сбрасывает весь буфер.
    public mutating func removeAll() {
        eventsBySequence.removeAll()
        sequenceByEventID.removeAll()
    }

    private static func isValid(_ event: MessageEventV1) -> Bool {
        guard event.schemaVersion == 1 else { return false }
        guard event.seq >= 1, event.seq <= maxSafeSequence else { return false }
        return !event.eventID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
