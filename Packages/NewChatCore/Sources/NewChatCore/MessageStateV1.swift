import Foundation

/// Краткоживущее состояние ОДНОГО отображаемого сообщения v1.
///
/// Хранит только то, что нужно для показа и восстановления: текущий снимок
/// сообщения, последнюю применённую позицию, удержанные из-за дыры события,
/// ограниченное окно уже потреблённых `event_id` и признак требования снимка.
/// Полного журнала текста и событий здесь нет. Текущий снимок содержит
/// серверную разметку блоков; состояние не строит её самостоятельно.
public struct MessageStateV1: Equatable, Sendable {
    /// Сколько последних `event_id` помнит окно повторов.
    public static let processedEventLimit = 256
    /// Ёмкость буфера событий, ждущих закрытия дыры.
    public static let bufferCapacity = 32

    /// Идентичность состояния: разговор и сообщение сервера.
    public let conversationID: String
    public let messageID: String

    /// Последний авторитетный снимок сообщения; `nil` до `message.start`.
    public internal(set) var message: ChatMessageV1?
    /// Последняя применённая (или базовая из снимка) позиция `seq`.
    public internal(set) var lastSequence: Int
    /// События дальше не применяются, пока адаптер не даст новый снимок.
    public internal(set) var requiresSnapshot: Bool
    /// Код терминальной ошибки/отмены из `message.error`.
    public internal(set) var lastErrorCode: String?
    /// Можно ли повторить запрос после терминальной ошибки.
    public internal(set) var retryable: Bool?
    /// События, удержанные до закрытия дыры; максимум `bufferCapacity`.
    public internal(set) var buffer: MessageEventBufferV1
    /// Позиция, после которой уже запрошено воспроизведение, пока дыра одна.
    public internal(set) var replayRequestedAfter: Int?

    /// Окно `event_id` → `seq` в порядке потребления, не больше 256 записей.
    internal private(set) var seenSequences: [String: Int]
    /// Порядок вытеснения окна: старейший элемент в начале.
    internal private(set) var seenOrder: [String]

    /// Новое пустое состояние: снимка ещё нет, базовая позиция 0.
    public init(conversationID: String, messageID: String) {
        self.conversationID = conversationID
        self.messageID = messageID
        self.message = nil
        self.lastSequence = 0
        self.requiresSnapshot = false
        self.lastErrorCode = nil
        self.retryable = nil
        self.buffer = MessageEventBufferV1(capacity: Self.bufferCapacity)
        self.replayRequestedAfter = nil
        self.seenSequences = [:]
        self.seenOrder = []
    }

    /// Восстановление из готового снимка истории: `event_seq` становится
    /// базовой позицией, дальше продолжаются только события после неё.
    public init(snapshot: ChatMessageV1) {
        self.conversationID = snapshot.conversationID
        self.messageID = snapshot.messageID
        self.message = snapshot
        self.lastSequence = snapshot.eventSeq
        self.requiresSnapshot = false
        self.lastErrorCode = nil
        self.retryable = nil
        self.buffer = MessageEventBufferV1(capacity: Self.bufferCapacity)
        self.replayRequestedAfter = nil
        self.seenSequences = [:]
        self.seenOrder = []
    }

    /// Терминальное сообщение заморожено: поздние события не применяются.
    public var isTerminal: Bool {
        guard let status = message?.status else { return false }
        switch status {
        case .streaming: return false
        case .complete, .error, .cancelled: return true
        }
    }

    /// Позиция потреблённого события, если оно ещё в окне наблюдения.
    public func processedSequence(forEventID eventID: String) -> Int? {
        seenSequences[eventID]
    }

    /// Фиксирует потреблённое событие в ограниченном окне, вытесняя
    /// старейшие записи по порядку поступления.
    internal mutating func recordProcessed(eventID: String, sequence: Int) {
        if seenSequences[eventID] == nil {
            seenOrder.append(eventID)
        }
        seenSequences[eventID] = sequence
        while seenOrder.count > Self.processedEventLimit {
            let evicted = seenOrder.removeFirst()
            seenSequences.removeValue(forKey: evicted)
        }
    }
}
