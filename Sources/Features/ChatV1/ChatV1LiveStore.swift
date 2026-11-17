import Foundation
import NewChatCore
import Observation

/// Живое состояние одного чата на ядре v1.
///
/// Своей логики разбора или порядка здесь нет: каждое событие уходит в
/// `MessageReducerV1`, а экран получает уже собранные сообщения. Хранилище
/// только раскладывает сообщения по идентификатору и запоминает эффекты,
/// которые редуктор попросил выполнить (снимок или воспроизведение). Сети,
/// таймеров и записи на диск здесь нет — их делает экран.
@MainActor
@Observable
public final class ChatV1LiveStore {
    /// Чат, историю и поток которого держит хранилище.
    public let conversationID: String

    /// Сообщения по времени: сначала история (прошлое), затем живой поток
    /// (настоящее) — независимо от того, что пришло раньше.
    public private(set) var messages: [ChatMessageV1] = []

    /// Сообщения, для которых редуктор попросил полный снимок: дальше их
    /// события не применяются, пока снимок не придёт.
    public private(set) var snapshotMessageIDs: Set<String> = []

    /// Сообщения, для которых открыта дыра в позициях; значение — позиция,
    /// после которой нужно воспроизведение.
    public private(set) var replayAfterByMessageID: [String: Int] = [:]

    /// Сообщения, чей снимок не пришёл: они показаны явной ошибкой с правом
    /// повтора, а не молчанием — решение ядра, не экрана.
    public private(set) var snapshotFailures: Set<String> = []

    /// Что экран должен перечитать из истории прямо сейчас: требование снимка
    /// и открытая дыра. Журнала событий у телефона нет, поэтому оба эффекта
    /// закрываются одним честным путём — сохранённым сообщением.
    public var recoveryMessageIDs: Set<String> {
        snapshotMessageIDs.union(replayAfterByMessageID.keys)
    }

    private var states: [String: MessageStateV1] = [:]
    private var indexByMessageID: [String: Int] = [:]
    /// Идентификаторы сообщений, пришедших историей, — граница прошлого.
    private var savedMessageIDs: Set<String> = []

    public init(conversationID: String) {
        self.conversationID = conversationID
    }

    /// Разложить сохранённую историю. Сообщение, которое уже пришло потоком,
    /// не подменяется и не дублируется: пузырь у сообщения один.
    ///
    /// История встаёт выше потока даже когда она пришла позже: живой ответ
    /// не может оказаться выше вопроса, на который отвечает.
    public func apply(saved savedMessages: [ChatMessageV1]) {
        for message in savedMessages where message.conversationID == conversationID {
            guard states[message.messageID] == nil else { continue }
            states[message.messageID] = MessageStateV1(snapshot: message)
            insert(message, fromHistory: true)
        }
    }

    /// Применить одно событие потока к своему сообщению.
    public func apply(_ event: MessageEventV1) {
        guard event.conversationID == conversationID else { return }

        let messageID = event.messageID
        var state = states[messageID] ?? MessageStateV1(conversationID: conversationID, messageID: messageID)
        let effects = MessageReducerV1.reduce(&state, event: event)
        states[messageID] = state
        register(effects, for: messageID)
        syncRequests(for: messageID, state: state)
        if let message = state.message {
            update(message)
            if message.status == .complete { snapshotFailures.remove(messageID) }
        }
    }

    /// Снимок применён: сообщение пересобрано из полной истории, запрос
    /// закрыт. Следующие события снова идут через редуктор.
    public func resolveSnapshot(with message: ChatMessageV1) {
        let state = MessageStateV1(snapshot: message)
        states[message.messageID] = state
        snapshotMessageIDs.remove(message.messageID)
        replayAfterByMessageID[message.messageID] = nil
        snapshotFailures.remove(message.messageID)
        update(message)
    }

    /// Снимок не пришёл (сеть, ошибка разбора, сообщения нет в истории):
    /// ожидание снимается, сообщение переходит в явную ошибку с правом
    /// повтора. Разбирает ядро — хранилище только передаёт факт.
    public func failSnapshot(for messageID: String, code: String = "snapshot_unavailable") {
        guard var state = states[messageID] else { return }
        _ = MessageReducerV1.snapshotFailed(&state, code: code)
        states[messageID] = state
        syncRequests(for: messageID, state: state)
        snapshotFailures.insert(messageID)
        if let message = state.message { update(message) }
    }

    /// Сообщение по идентификатору — для проверок и точечного обновления.
    public func message(id: String) -> ChatMessageV1? {
        states[id]?.message
    }

    // MARK: - Раскладка

    /// Эффект редуктора не выбрасывается: он сразу становится запросом
    /// экрана. Повторный такой же эффект ничего не добавляет.
    private func register(_ effects: [MessageEffectV1], for messageID: String) {
        for effect in effects {
            switch effect {
            case .requestSnapshot:
                snapshotMessageIDs.insert(messageID)
            case let .requestReplay(after):
                // Воспроизведения событий телефон не умеет: дыру закрывает
                // тот же снимок из истории.
                snapshotMessageIDs.insert(messageID)
                replayAfterByMessageID[messageID] = after
            }
        }
    }

    /// Запросы к серверу повторяют решение редуктора, а не копятся: закрытая
    /// дыра и загруженный снимок снова снимают запрос.
    private func syncRequests(for messageID: String, state: MessageStateV1) {
        if state.requiresSnapshot {
            snapshotMessageIDs.insert(messageID)
        } else if state.replayRequestedAfter == nil {
            snapshotMessageIDs.remove(messageID)
        }
        replayAfterByMessageID[messageID] = state.replayRequestedAfter
    }

    private func insert(_ message: ChatMessageV1, fromHistory: Bool) {
        guard indexByMessageID[message.messageID] == nil else {
            update(message)
            return
        }
        let index: Int
        if fromHistory {
            savedMessageIDs.insert(message.messageID)
            index = messages.firstIndex { !savedMessageIDs.contains($0.messageID) } ?? messages.count
        } else {
            index = messages.count
        }
        messages.insert(message, at: index)
        reindex(from: index)
    }

    private func update(_ message: ChatMessageV1) {
        guard let index = indexByMessageID[message.messageID] else {
            insert(message, fromHistory: false)
            return
        }
        messages[index] = message
    }

    private func reindex(from index: Int) {
        for position in index..<messages.count {
            indexByMessageID[messages[position].messageID] = position
        }
    }
}
