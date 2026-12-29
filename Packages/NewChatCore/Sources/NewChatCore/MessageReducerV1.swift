import Foundation

/// Чистая сборка состояния одного сообщения v1 из готовых событий.
///
/// Порядок и допуск решает существующий `MessageEventGateV1`; здесь только
/// применение, удержание событий до закрытия дыры, ограниченное окно
/// `event_id` и решение о восстановлении. Ни сети, ни таймеров, ни диска,
/// ни локального разбора Markdown: `content`, серверная разметка и хвост
/// сохраняются из событий без построения раскладки на клиенте.
public enum MessageReducerV1 {
    /// Применяет одно событие к состоянию и возвращает запрошенные эффекты.
    /// Эффекты не выполняются внутри: их исполняет адаптер.
    public static func reduce(
        _ state: inout MessageStateV1,
        event: MessageEventV1
    ) -> [MessageEffectV1] {
        var decision = MessageEventGateV1.evaluate(
            event,
            conversationID: state.conversationID,
            messageID: state.messageID,
            lastSequence: state.lastSequence,
            seenEventSequences: state.seenSequences,
            isTerminal: state.isTerminal,
            requiresSnapshot: state.requiresSnapshot
        )

        // Подписка в середине хода: телефон не видел начала сообщения, значит
        // не видел и первых позиций. Пока состояние пусто, первое живое
        // событие задаёт точку входа — это не дыра (§4).
        if decision == .buffer || decision == .apply,
           state.message == nil,
           state.lastSequence == 0,
           event.seq > 1 {
            state.lastSequence = event.seq - 1
            decision = .apply
        }

        switch decision {
        case .ignore:
            return []

        case .requestSnapshot:
            return enterSnapshotRecovery(&state)

        case .buffer:
            switch state.buffer.insert(event) {
            case .inserted:
                return replayEffects(&state)
            case .duplicate:
                return []
            case .conflict, .overflow, .invalid:
                return enterSnapshotRecovery(&state)
            }

        case .apply:
            // Удержанное событие с той же позицией или тот же event_id на
            // другой позиции проверяются ДО применения.
            guard resolvePendingConflict(&state, event: event) else {
                return enterSnapshotRecovery(&state)
            }
            var effects = apply(&state, event: event)
            guard !state.requiresSnapshot else { return effects }
            effects += drainHeld(&state)
            guard !state.requiresSnapshot else { return effects }
            effects += replayEffects(&state)
            return effects
        }
    }

    // MARK: - Применение

    /// Применяет событие, уже прошедшее gate. Возвращает
    /// `[.requestSnapshot]`, если данные нарушают контракт.
    private static func apply(
        _ state: inout MessageStateV1,
        event: MessageEventV1
    ) -> [MessageEffectV1] {
        // Ревизия сообщения только растёт. Исключение — `message.start`,
        // открывающий сообщение с пустым состоянием.
        if let current = state.message, event.messageRevision <= current.revision {
            return enterSnapshotRecovery(&state)
        }

        // Начала хода телефон не видел: опорой становится первое живое
        // событие. Содержимое до точки входа не выдумывается — его просто нет.
        if state.message == nil,
           event.seq == state.lastSequence + 1,
           !isMessageBoundary(event.payload) {
            state.message = entryMessage(state, event: event)
        }

        switch (event.type, event.payload) {
        case let (.messageStart, .messageStart(snapshot)):
            guard event.seq == state.lastSequence + 1,
                  state.message == nil,
                  snapshot.status == .streaming,
                  snapshotMatches(snapshot, event: event)
            else { return enterSnapshotRecovery(&state) }

            state.message = snapshot
            state.lastSequence = event.seq
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.blockStart, .blockStart(block)):
            guard let current = state.message,
                  current.status == .streaming,
                  block.status == .streaming,
                  block.revision >= 1
            else { return enterSnapshotRecovery(&state) }

            var blocks = current.blocks
            if blocks.contains(where: { $0.blockID == block.blockID }) {
                // Повторный `block.start` для уже начатого блока — нарушение
                // (§4): показанный текст не портим, уходим за снимком.
                return enterSnapshotRecovery(&state)
            }
            blocks.append(block)

            state.message = updated(current, blocks: blocks, event: event)
            state.lastSequence = event.seq
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.blockUpdate, .blockUpdate(block)):
            guard let current = state.message,
                  current.status == .streaming,
                  block.status == .streaming,
                  case let .step(step) = block.kind,
                  step.state == "running", step.t3Link != nil, step.output == nil,
                  let index = current.blocks.firstIndex(where: { $0.blockID == block.blockID }),
                  current.blocks[index].status == .streaming,
                  case let .step(previous) = current.blocks[index].kind,
                  previous.state == "running",
                  previous.title == step.title,
                  block.revision == current.blocks[index].revision + 1
            else { return enterSnapshotRecovery(&state) }
            // Полный типизированный блок: заменяем только эту позицию;
            // ни текст, ни соседние действия не пересобираем.
            var blocks = current.blocks
            blocks[index] = block
            state.message = updated(current, blocks: blocks, event: event)
            state.lastSequence = event.seq
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.blockDelta, .blockDelta(delta)):
            guard let current = state.message,
                  current.status == .streaming,
                  let index = current.blocks.firstIndex(where: { $0.blockID == delta.blockID })
            else { return enterSnapshotRecovery(&state) }

            let block = current.blocks[index]
            // Дельта приращивает ровно строку своего вида: `text` и `thinking`
            // дописываются, остальным дописывать некуда — это расхождение с
            // сервером.
            guard block.status == .streaming,
                  delta.blockType == nil || delta.blockType == block.type,
                  let appendedKind = MessageBlockAppendingV1.appending(
                      delta.appendText,
                      to: block.kind
                  )
            else { return enterSnapshotRecovery(&state) }

            var blocks = current.blocks
            // Готовая разметка сервера (владелец 19.11.2026) приходит с дельтой
            // целиком и заменяет прежнюю. Без неё блок остаётся как был.
            let markup = delta.textBlocks ?? block.textBlocks
            // Хвост после разметки растёт с каждой дельтой: прежний оставил бы
            // конец ответа невидимым (`MessageBlockV1.textTail`).
            let tail = delta.textTail ?? block.textTail
            if delta.revision > block.revision {
                // Дельта несёт только приращение: пропуск ревизии — неполная
                // дельта, восстановить текст можно лишь снимком.
                guard delta.revision == block.revision + 1 else {
                    return enterSnapshotRecovery(&state)
                }
                blocks[index] = MessageBlockV1(
                    blockID: block.blockID,
                    type: block.type,
                    revision: delta.revision,
                    status: block.status,
                    kind: appendedKind,
                    textBlocks: markup,
                    textTail: tail
                )
            } else if delta.textBlocks != nil || delta.textTail != nil {
                // Ревизия не выше текущей: текст не откатывается, но показать
                // готовую разметку и хвост можно — они относятся ко всему блоку.
                blocks[index] = block.with(textBlocks: markup, textTail: tail)
            }

            state.message = updated(current, blocks: blocks, event: event)
            state.lastSequence = event.seq
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.blockComplete, .blockComplete(block)):
            guard let current = state.message,
                  current.status == .streaming,
                  block.status == .complete,
                  block.revision >= 1,
                  let index = current.blocks.firstIndex(where: { $0.blockID == block.blockID })
            else { return enterSnapshotRecovery(&state) }

            var blocks = current.blocks
            if block.revision > blocks[index].revision {
                // Полный блок авторитетен для своей позиции; тип может
                // безопасно стать неизвестным, его сохраняем как есть.
                blocks[index] = block
            }

            state.message = updated(current, blocks: blocks, event: event)
            state.lastSequence = event.seq
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.messageComplete, .messageComplete(snapshot)):
            guard snapshot.status == .complete,
                  snapshotMatches(snapshot, event: event)
            else { return enterSnapshotRecovery(&state) }

            state.message = snapshot
            state.lastSequence = event.seq
            state.lastErrorCode = nil
            state.retryable = nil
            state.buffer.removeAll()
            state.replayRequestedAfter = nil
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        case let (.messageError, .messageError(snapshot, code, retryable)):
            guard snapshot.status == .error || snapshot.status == .cancelled,
                  snapshotMatches(snapshot, event: event),
                  !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return enterSnapshotRecovery(&state) }

            state.message = snapshot
            state.lastSequence = event.seq
            state.lastErrorCode = code
            state.retryable = retryable
            state.buffer.removeAll()
            state.replayRequestedAfter = nil
            state.recordProcessed(eventID: event.eventID, sequence: event.seq)
            return []

        default:
            // Пара type/payload не совпала или инициализатор собран вручную
            // в обход wire-проверок.
            return enterSnapshotRecovery(&state)
        }
    }

    // MARK: - Дренаж и replay

    /// Применяет идущие подряд удержанные события. Без рекурсии: цикл по
    /// возрастающей позиции. Тот же набор правил, что у обычного события.
    private static func drainHeld(_ state: inout MessageStateV1) -> [MessageEffectV1] {
        var effects: [MessageEffectV1] = []
        while !state.requiresSnapshot,
              let held = state.buffer.pop(sequence: state.lastSequence + 1) {
            effects += apply(&state, event: held)
        }
        return effects
    }

    /// Запрашивает replay, только если открыта дыра и для этой позиции
    /// запрос ещё не сделан. Закрытая дыра забывает прошлый запрос.
    private static func replayEffects(_ state: inout MessageStateV1) -> [MessageEffectV1] {
        guard state.buffer.count > 0 else {
            state.replayRequestedAfter = nil
            return []
        }
        guard state.replayRequestedAfter != state.lastSequence else { return [] }
        state.replayRequestedAfter = state.lastSequence
        return [.requestReplay(after: state.lastSequence)]
    }

    // MARK: - Восстановление снимком

    /// Замораживает применение, очищает удержанное и просит один снимок.
    /// Уже показанное сообщение остаётся на экране.
    private static func enterSnapshotRecovery(_ state: inout MessageStateV1) -> [MessageEffectV1] {
        state.buffer.removeAll()
        state.replayRequestedAfter = nil
        guard !state.requiresSnapshot else { return [] }
        state.requiresSnapshot = true
        return [.requestSnapshot]
    }

    /// Снимка не будет: сообщение переходит в явную ошибку с правом повтора,
    /// а не замирает молча. Показанный текст остаётся, курсор набора снят —
    /// недописанный блок больше не выглядит растущим.
    ///
    /// Это решение ядра, а не экрана: экран только сообщает факт «снимка нет»,
    /// ядро решает, что с сообщением и что показывать.
    public static func snapshotFailed(
        _ state: inout MessageStateV1,
        code: String = "snapshot_unavailable"
    ) -> [MessageEffectV1] {
        state.buffer.removeAll()
        state.replayRequestedAfter = nil
        state.requiresSnapshot = false
        // Пока ход идёт, отсутствие снимка — ожидание, а не ошибка (§4):
        // живые события и следующее перечитывание продолжают приниматься.
        guard state.isTerminal, let current = state.message else { return [] }
        state.lastErrorCode = code
        state.retryable = true
        state.message = ChatMessageV1(
            schemaVersion: current.schemaVersion,
            conversationID: current.conversationID,
            messageID: current.messageID,
            revision: current.revision,
            eventSeq: max(state.lastSequence, current.eventSeq),
            role: current.role,
            status: .error,
            origin: current.origin,
            blocks: current.blocks.map(closed),
            partial: current.partial
        )
        return []
    }

    /// Событие, которое само задаёт сообщение целиком или закрывает его:
    /// оболочка из него не строится.
    private static func isMessageBoundary(_ payload: MessageEventPayloadV1) -> Bool {
        switch payload {
        case .messageStart, .messageComplete, .messageError:
            return true
        case .blockStart, .blockUpdate, .blockDelta, .blockComplete:
            return false
        }
    }

    /// Оболочка сообщения, начало которого телефон не видел: подписка пришла
    /// в середине хода. Роль и статус — из контракта живого ответа, содержимое —
    /// только из пришедшего события.
    private static func entryMessage(
        _ state: MessageStateV1,
        event: MessageEventV1
    ) -> ChatMessageV1 {
        var blocks: [MessageBlockV1] = []
        switch event.payload {
        case let .blockComplete(block):
            blocks = [block]
        case let .blockDelta(delta):
            // A missing block.start is not evidence that the block is text.
            // Old servers without a type must recover an authoritative snapshot.
            if delta.blockType == "thinking" {
                blocks = [MessageBlockV1(blockID: delta.blockID, type: "thinking",
                    revision: max(delta.revision - 1, 0), status: .streaming,
                    kind: .thinking(MessageThinkingV1(content: "", collapsed: true)))]
            } else if delta.blockType == "text" {
                blocks = [MessageBlockV1(blockID: delta.blockID,
                    revision: max(delta.revision - 1, 0), status: .streaming, text: "")]
            }
        default:
            break
        }
        return ChatMessageV1(
            schemaVersion: 1,
            conversationID: state.conversationID,
            messageID: state.messageID,
            revision: event.messageRevision,
            eventSeq: event.seq,
            role: .assistant,
            status: .streaming,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: blocks
        )
    }

    /// Блок как показан: тип и ревизия те же, набор завершён.
    private static func closed(_ block: MessageBlockV1) -> MessageBlockV1 {
        MessageBlockV1(
            blockID: block.blockID,
            type: block.type,
            revision: block.revision,
            status: .complete,
            kind: block.kind
        )
    }

    // MARK: - Столкновения с удержанным

    /// `false` — удержанное событие противоречит пришедшему exact-next.
    private static func resolvePendingConflict(
        _ state: inout MessageStateV1,
        event: MessageEventV1
    ) -> Bool {
        if let held = state.buffer.event(sequence: event.seq) {
            guard held.eventID == event.eventID else { return false }
            // Копия того же события: снимаем её, чтобы дренаж не применил
            // событие дважды.
            _ = state.buffer.pop(sequence: event.seq)
            return true
        }
        if let heldSequence = state.buffer.sequence(forEventID: event.eventID) {
            return heldSequence == event.seq
        }
        return true
    }

    // MARK: - Проверки и сборка снимка

    /// Полный снимок обязан совпадать с конвертом по IDs, ревизии и позиции.
    private static func snapshotMatches(_ message: ChatMessageV1, event: MessageEventV1) -> Bool {
        message.conversationID == event.conversationID
            && message.messageID == event.messageID
            && message.revision == event.messageRevision
            && message.eventSeq == event.seq
    }

    /// Обновляет ревизию/позицию снимка по конверту, сохраняя остальные поля.
    private static func updated(
        _ message: ChatMessageV1,
        blocks: [MessageBlockV1],
        event: MessageEventV1
    ) -> ChatMessageV1 {
        ChatMessageV1(
            schemaVersion: message.schemaVersion,
            conversationID: message.conversationID,
            messageID: message.messageID,
            revision: event.messageRevision,
            eventSeq: event.seq,
            role: message.role,
            status: message.status,
            origin: message.origin,
            blocks: blocks
        )
    }
}
