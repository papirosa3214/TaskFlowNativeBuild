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

    /// Сообщения в порядке появления: сначала история, затем поток.
    public private(set) var messages: [ChatMessageV1] = []

    /// Сообщения, для которых редуктор попросил полный снимок: дальше их
    /// события не применяются, пока снимок не придёт.
    public private(set) var snapshotMessageIDs: Set<String> = []

    /// Сообщения, для которых открыта дыра в позициях; значение — позиция,
    /// после которой нужно воспроизведение.
    public private(set) var replayAfterByMessageID: [String: Int] = [:]

    private var states: [String: MessageStateV1] = [:]
    private var indexByMessageID: [String: Int] = [:]

    public init(conversationID: String) {
        self.conversationID = conversationID
    }

    /// Разложить сохранённую историю. Сообщение, которое уже пришло потоком,
    /// не подменяется и не дублируется: пузырь у сообщения один.
    public func apply(saved savedMessages: [ChatMessageV1]) {
        for message in savedMessages where message.conversationID == conversationID {
            guard states[message.messageID] == nil else { continue }
            states[message.messageID] = MessageStateV1(snapshot: message)
            insert(message)
        }
    }

    /// Применить одно событие потока к своему сообщению.
    public func apply(_ event: MessageEventV1) {
        guard event.conversationID == conversationID else { return }

        let messageID = event.messageID
        var state = states[messageID] ?? MessageStateV1(conversationID: conversationID, messageID: messageID)
        _ = MessageReducerV1.reduce(&state, event: event)
        states[messageID] = state
        syncRequests(for: messageID, state: state)
        if let message = state.message { update(message) }
    }

    /// Сообщение по идентификатору — для проверок и точечного обновления.
    public func message(id: String) -> ChatMessageV1? {
        states[id]?.message
    }

    /// Снимок применён: сообщение пересобрано из полной истории, запрос
    /// закрыт. Следующие события снова идут через редуктор.
    public func resolveSnapshot(with message: ChatMessageV1) {
        let state = MessageStateV1(snapshot: message)
        states[message.messageID] = state
        snapshotMessageIDs.remove(message.messageID)
        replayAfterByMessageID[message.messageID] = nil
        update(message)
    }

    // MARK: - Раскладка

    /// Запросы к серверу повторяют решение редуктора, а не копятся: закрытая
    /// дыра и загруженный снимок снова снимают запрос.
    private func syncRequests(for messageID: String, state: MessageStateV1) {
        if state.requiresSnapshot {
            snapshotMessageIDs.insert(messageID)
        } else {
            snapshotMessageIDs.remove(messageID)
        }
        replayAfterByMessageID[messageID] = state.replayRequestedAfter
    }

    private func insert(_ message: ChatMessageV1) {
        guard indexByMessageID[message.messageID] == nil else {
            update(message)
            return
        }
        indexByMessageID[message.messageID] = messages.count
        messages.append(message)
    }

    private func update(_ message: ChatMessageV1) {
        guard let index = indexByMessageID[message.messageID] else {
            insert(message)
            return
        }
        messages[index] = message
    }
}
