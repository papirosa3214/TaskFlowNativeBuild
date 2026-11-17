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
    /// Порядок строк истории в том виде, в каком его отдал сервер: позиция
    /// сообщения — серверный порядок, другого ключа у записи нет.
    private var historyIDs: [String] = []

    public init(conversationID: String) {
        self.conversationID = conversationID
    }

    /// Разложить сохранённую историю.
    ///
    /// Строка занимает свою серверную позицию: порядок в ответе сервера и есть
    /// порядок ленты. Если для живого сообщения строка уже есть, состояние с
    /// ней сливается — позиция и метаданные серверные, текст — более полный
    /// (§4 `ARCHITECTURE-v1.md`). Поэтому перечитывание истории не вставляет
    /// новую строку перед уже показанным живым ответом.
    public func apply(saved savedMessages: [ChatMessageV1]) {
        let rows = savedMessages.filter { $0.conversationID == conversationID }
        guard !rows.isEmpty else { return }

        // Страница истории читается целиком (`ChatV1HistoryLoading.pageSize`
        // = 200, пагинации нет): её строки заменяются, а чужие идентификаторы
        // просто остаются на своих местах.
        let pageIDs = rows.map(\.messageID)
        let pageSet = Set(pageIDs)
        historyIDs = historyIDs.filter { !pageSet.contains($0) } + pageIDs

        for row in rows {
            guard var state = states[row.messageID] else {
                states[row.messageID] = MessageStateV1(snapshot: row)
                continue
            }
            _ = MessageReducerV1.mergeSaved(&state, row: row)
            states[row.messageID] = state
            syncRequests(for: row.messageID, state: state)
            recordSnapshotOutcome(for: row.messageID, state: state)
        }

        reorder()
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
            // Любое закрытое состояние снимает плашку сбоя снимка: сервер
            // закрыл сообщение сам — восстанавливать нечего.
            if message.status != .streaming { snapshotFailures.remove(messageID) }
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

    /// Снимок не пришёл (сеть, ошибка разбора, сообщения нет в истории).
    /// Разбирает ядро, а хранилище только передаёт факт: пока ход идёт, это
    /// ожидание, а не ошибка; плашка ставится лишь для закрытого сообщения,
    /// у которого есть строка в ленте.
    public func failSnapshot(for messageID: String, code: String = "snapshot_unavailable") {
        guard var state = states[messageID] else { return }
        _ = MessageReducerV1.snapshotFailed(&state, code: code)
        states[messageID] = state
        syncRequests(for: messageID, state: state)
        recordSnapshotOutcome(for: messageID, state: state)
        if let message = state.message { update(message) }
    }

    /// Плашка сбоя снимка — только терминальная ошибка и только для
    /// сообщения, которое реально есть в ленте.
    private func recordSnapshotOutcome(for messageID: String, state: MessageStateV1) {
        if state.message?.status == .error,
            (state.lastErrorCode == "snapshot_unavailable" || state.lastErrorCode == "snapshot_incomplete") {
            if indexByMessageID[messageID] != nil { snapshotFailures.insert(messageID) }
        } else {
            snapshotFailures.remove(messageID)
        }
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

    private func insert(_ message: ChatMessageV1) {
        guard indexByMessageID[message.messageID] == nil else {
            update(message)
            return
        }
        messages.append(message)
        indexByMessageID[message.messageID] = messages.count - 1
    }

    private func update(_ message: ChatMessageV1) {
        guard let index = indexByMessageID[message.messageID] else {
            insert(message)
            return
        }
        messages[index] = message
    }

    /// Расставить ленту по серверному порядку строк: сначала история в том
    /// порядке, в каком её отдал сервер, затем живое, для которого строки ещё
    /// нет. Позиция сообщения не зависит от того, что пришло первым.
    private func reorder() {
        guard !historyIDs.isEmpty else { return }
        let historySet = Set(historyIDs)
        var arranged: [ChatMessageV1] = []
        arranged.reserveCapacity(messages.count)
        for id in historyIDs {
            if let message = states[id]?.message { arranged.append(message) }
        }
        for message in messages where !historySet.contains(message.messageID) {
            arranged.append(message)
        }
        messages = arranged
        indexByMessageID.removeAll(keepingCapacity: true)
        reindex(from: 0)
    }

    private func reindex(from index: Int) {
        guard index < messages.count else { return }
        for position in index..<messages.count {
            indexByMessageID[messages[position].messageID] = position
        }
    }
}
