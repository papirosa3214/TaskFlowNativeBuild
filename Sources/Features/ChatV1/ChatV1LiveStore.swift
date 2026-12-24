import Foundation
import NewChatCore
import Observation

/// Живое состояние одного чата на ядре v1.
///
/// **Ленты здесь нет.** Экран показывает базу (`LocalStore.v1FeedUpdates`), а
/// хранилище только применяет события редуктором и пишет тело черновика в базу
/// (`chat_v1_draft`). Своей логики разбора или порядка здесь нет: порядок
/// задаёт база, а слияние двух представлений в памяти убрано
/// (17.11.2026, `ARCHITECTURE-v1.md` §4.1) — сохранённая строка закрывает
/// черновик одной транзакцией в слое хранения.
///
/// Сети и таймеров экрана тут нет. Есть одно окно записи — батчирование дельт
/// (`DraftWriteBatch`): текст ответа растёт десятками дельт в секунду, и писать
/// тело на каждую из них значит десятки транзакций в секунду. Закрывающее
/// событие пишется сразу: перезапуск посреди хода не должен терять хвост.
@MainActor
@Observable
public final class ChatV1LiveStore {
    /// Чат, историю и поток которого держит хранилище.
    public let conversationID: String

    /// Сообщения, для которых редуктор попросил полный снимок: дальше их
    /// события не применяются, пока снимок не придёт.
    public private(set) var snapshotMessageIDs: Set<String> = []

    /// Сообщения, для которых открыта дыра в позициях; значение — позиция,
    /// после которой нужно воспроизведение.
    public private(set) var replayAfterByMessageID: [String: Int] = [:]

    /// Сообщения, чей снимок не пришёл: они показаны явной ошибкой с правом
    /// повтора, а не молчанием — решение ядра, не экрана.
    public private(set) var snapshotFailures: Set<String> = []

    /// Сообщения, которые только что закрылись в потоке (ход закончился, а
    /// сохранённой строки в базе ещё нет). Черновик обязан уступить строке с
    /// серверным номером, иначе следующий вопрос владельца встанет выше ответа:
    /// у черновика номера нет, и база ставит его в конец ленты
    /// (`LocalStore.fetchFeedWindow`).
    public private(set) var closedMessageIDs: Set<String> = []

    /// Что экран должен перечитать из истории прямо сейчас: требование снимка,
    /// открытая дыра и закрывшийся ход. Журнала событий у телефона нет,
    /// поэтому все три эффекта закрываются одним честным путём — сохранённым
    /// сообщением.
    public var recoveryMessageIDs: Set<String> {
        snapshotMessageIDs.union(replayAfterByMessageID.keys).union(closedMessageIDs)
    }

    /// Нужен ли сообщению снимок из истории (сломанная нумерация, дыра), а не
    /// только закрывшаяся строка. Разница видна экрану: у снимка нет строки —
    /// это отказ, а у закрывшегося хода — ещё нет строки, и это ожидание.
    public func requiresSnapshot(_ messageID: String) -> Bool {
        snapshotMessageIDs.contains(messageID) || replayAfterByMessageID[messageID] != nil
    }

    /// Последняя ошибка записи черновика. Экран её не показывает: лента всё
    /// равно читается из базы, а беду видно по пустому после перезапуска
    /// ответу. Поле нужно проверкам и отчёту.
    public private(set) var lastWriteError: String?

    /// Состояния сообщений: кэш редуктора, а НЕ лента. Живёт, чтобы применять
    /// дельты (`lastSequence`, буфер, запрет событий после закрытия), и
    /// переживать не обязан: пропавшее состояние восстанавливается снимком из
    /// истории (базы), как и раньше.
    private var states: [String: MessageStateV1] = [:]

    private let drafts: ChatV1DraftStore
    /// Окно батчирования записи черновика.
    private let writeDelay: Duration
    private var batch = DraftWriteBatch()
    private var flushTask: Task<Void, Never>?

    public init(conversationID: String) {
        self.conversationID = conversationID
        self.drafts = LocalStore.shared
        self.writeDelay = .milliseconds(150)
    }

    init(conversationID: String, drafts: ChatV1DraftStore, writeDelay: Duration = .milliseconds(150)) {
        self.conversationID = conversationID
        self.drafts = drafts
        self.writeDelay = writeDelay
    }

    /// Применить одно событие потока к своему сообщению.
    ///
    /// Результат применения — не лента, а тело черновика в базе: экран увидит
    /// выросший текст потому, что наблюдение базы его перечитает.
    public func apply(_ event: MessageEventV1) {
        guard event.conversationID == conversationID else { return }

        let messageID = event.messageID
        // Закрытое состояние до этого события: закрывшийся ход просит
        // сохранённую строку один раз, а не на каждое запоздавшее событие.
        let wasClosed = states[messageID]?.message.map { $0.status != .streaming } ?? false
        var state = states[messageID] ?? MessageStateV1(conversationID: conversationID, messageID: messageID)
        let effects = MessageReducerV1.reduce(&state, event: event)
        states[messageID] = state
        register(effects, for: messageID)
        syncRequests(for: messageID, state: state)

        guard let message = state.message else { return }
        if message.status == .streaming {
            // Начало хода, шаг и размышление пишутся сразу: окно 150 мс
            // держало пустой пузырь до первого текста.
            if Self.commitsStreamingImmediately(message) {
                writeNow(message)
            } else {
                scheduleWrite(message)
            }
        } else {
            // Любое закрытое состояние снимает плашку сбоя снимка: сервер
            // закрыл сообщение сам — восстанавливать нечего.
            snapshotFailures.remove(messageID)
            // Закрытое тело пишется сразу, а не через окно: иначе уход из
            // приложения сразу после ответа оставил бы на телефоне обрывок.
            writeNow(message)
            // Конец хода: черновик уступит сохранённой строке с серверным
            // номером, которую экран заберёт из истории (`recoveryMessageIDs`).
            if !wasClosed { closedMessageIDs.insert(messageID) }
        }
    }

    /// Reopen from the server's canonical v1 snapshot. Never replace a newer
    /// streaming state or resurrect a completed message. Any held, newer
    /// events are reduced normally, with their original block types.
    @discardableResult
    func restoreLiveSnapshot(_ snapshot: ChatMessageV1) -> Bool {
        guard snapshot.conversationID == conversationID, snapshot.status == .streaming else { return false }
        let id = snapshot.messageID
        let prior = states[id]
        guard prior?.isTerminal != true, (prior?.lastSequence ?? 0) <= snapshot.eventSeq else { return false }
        let newer = prior?.buffer.sequences.compactMap { sequence in
            sequence > snapshot.eventSeq ? prior?.buffer.event(sequence: sequence) : nil
        } ?? []
        var state = MessageStateV1(snapshot: snapshot)
        var effects: [MessageEffectV1] = []
        for event in newer { effects += MessageReducerV1.reduce(&state, event: event) }
        states[id] = state
        resolveSnapshot(messageID: id)
        register(effects, for: id)
        syncRequests(for: id, state: state)
        if state.isTerminal { closedMessageIDs.insert(id) }
        if let message = state.message { writeNow(message) }
        return true
    }

    /// Сохранённой строки закрывшегося хода ещё нет: ждать её будет `chat:new`,
    /// а не повторный запрос истории на каждое следующее событие.
    public func dropClosed(_ messageID: String) {
        closedMessageIDs.remove(messageID)
    }

    /// Снимок применён: ожидание закрыто, следующие события снова идут через
    /// редуктор. Сама восстановленная строка уже записана в базу
    /// (`commitSaved(_:messageID:)`) — ленты в памяти у хранилища нет.
    public func resolveSnapshot(messageID: String) {
        states[messageID] = states[messageID] ?? MessageStateV1(
            conversationID: conversationID,
            messageID: messageID
        )
        snapshotMessageIDs.remove(messageID)
        replayAfterByMessageID[messageID] = nil
        snapshotFailures.remove(messageID)
        closedMessageIDs.remove(messageID)
    }

    /// Снимок не пришёл (сеть, ошибка разбора, сообщения нет в истории).
    /// Разбирает ядро, а хранилище только передаёт факт: пока ход идёт, это
    /// ожидание, а не ошибка; плашка ставится лишь для закрытого сообщения
    /// (`snapshot_unavailable`), у которого есть строка в ленте — наличие
    /// строки проверяет экран, потому что лента теперь его.
    public func failSnapshot(for messageID: String, code: String = "snapshot_unavailable") {
        guard var state = states[messageID] else { return }
        _ = MessageReducerV1.snapshotFailed(&state, code: code)
        states[messageID] = state
        syncRequests(for: messageID, state: state)
        recordSnapshotOutcome(for: messageID, state: state)
    }

    /// Записать сохранённую строку в базу: upsert `message` и удаление
    /// черновика с тем же `id` — одна транзакция (`LocalStore.commitSaved`).
    ///
    /// Так закрывается снимок: восстановленный текст обязан попасть в базу, а
    /// не только в память, иначе перезапуск вернул бы обрывок черновика.
    public func commitSaved(_ payload: Data, messageID: String) throws {
        // Отложенная запись черновика отменяется: иначе она вернула бы в ленту
        // строку, которую только что закрыла сохранённая.
        batch.discard(messageID: messageID)
        try drafts.commitSaved(chatID: conversationID, payload: payload)
        resolveSnapshot(messageID: messageID)
    }

    /// Записать всё отложенное немедленно: уход экрана с чата, конец хода,
    /// проверка. Дальше события снова копятся в окне.
    public func flushDrafts() {
        flushTask?.cancel()
        flushTask = nil
        flushPendingWrites()
    }

    /// Сообщение из кэша редуктора — для проверок и точечных решений экрана.
    /// Это НЕ лента: показывать нужно строки базы.
    public func message(id: String) -> ChatMessageV1? {
        states[id]?.message
    }

    // MARK: - Запись черновика

    /// Пока в ходе нет текста, батч не нужен: иначе пилюля и шаги ждут дельту.
    static func commitsStreamingImmediately(_ message: ChatMessageV1) -> Bool {
        !message.blocks.contains { block in
            if case .text(_, let content) = block.kind { return !content.isEmpty }
            return false
        }
    }

    /// Поставить тело в окно записи. Дельты одного ответа склеиваются: на диск
    /// уйдёт последнее тело, а не каждое.
    private func scheduleWrite(_ message: ChatMessageV1) {
        batch.enqueue(messageID: message.messageID, payload: message.jsonData)
        guard flushTask == nil else { return }
        let delay = writeDelay
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flushPendingWrites()
        }
    }

    /// Записать закрытое сообщение сразу и убрать его из окна.
    private func writeNow(_ message: ChatMessageV1) {
        batch.discard(messageID: message.messageID)
        write(message)
    }

    private func flushPendingWrites() {
        flushTask = nil
        for item in batch.drain() {
            write(DraftWrite(messageID: item.messageID, payload: item.payload))
        }
    }

    private func write(_ message: ChatMessageV1) {
        write(DraftWrite(messageID: message.messageID, payload: message.jsonData))
    }

    private func write(_ draft: DraftWrite) {
        do {
            try drafts.upsertV1Draft(
                chatID: conversationID,
                messageID: draft.messageID,
                payload: draft.payload
            )
            lastWriteError = nil
        } catch {
            lastWriteError = "\(error)"
        }
    }

    /// Тело черновика, готовое к записи.
    private struct DraftWrite {
        let messageID: String
        let payload: Data
    }

    // MARK: - Решения ядра

    /// Плашка сбоя снимка — только терминальная ошибка `snapshot_unavailable`.
    private func recordSnapshotOutcome(for messageID: String, state: MessageStateV1) {
        if state.message?.status == .error, state.lastErrorCode == "snapshot_unavailable" {
            snapshotFailures.insert(messageID)
        } else {
            snapshotFailures.remove(messageID)
        }
    }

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
}
