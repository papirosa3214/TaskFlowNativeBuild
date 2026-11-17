import XCTest
@testable import NewChatCore

/// Контракт редуктора одного отображаемого сообщения v1.
/// Только сборка краткоживущего состояния из готовых событий: без сети,
/// таймеров, диска, UI и локального разбора Markdown.
final class MessageReducerV1Tests: XCTestCase {
    // MARK: - Сборка событий

    private func textBlock(
        id: String = "msg-1:text:0",
        revision: Int = 1,
        content: String = "",
        status: MessageBlockStatusV1 = .streaming
    ) -> MessageBlockV1 {
        MessageBlockV1(
            blockID: id,
            revision: revision,
            status: status,
            text: content
        )
    }

    private func message(
        revision: Int,
        eventSeq: Int,
        status: MessageStatusV1 = .streaming,
        blocks: [MessageBlockV1] = [],
        conversationID: String = "conv-1",
        messageID: String = "msg-1",
        partial: Bool = false
    ) -> ChatMessageV1 {
        ChatMessageV1(
            conversationID: conversationID,
            messageID: messageID,
            revision: revision,
            eventSeq: eventSeq,
            role: .assistant,
            status: status,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: blocks,
            partial: partial
        )
    }

    private func event(
        _ type: MessageEventTypeV1,
        seq: Int,
        revision: Int,
        payload: MessageEventPayloadV1,
        eventID: String? = nil,
        conversationID: String = "conv-1",
        messageID: String = "msg-1"
    ) -> MessageEventV1 {
        MessageEventV1(
            eventID: eventID ?? "evt-\(seq)",
            conversationID: conversationID,
            messageID: messageID,
            seq: seq,
            messageRevision: revision,
            type: type,
            payload: payload
        )
    }

    private func startEvent(
        seq: Int = 1,
        revision: Int = 1,
        eventID: String? = nil,
        conversationID: String = "conv-1",
        messageID: String = "msg-1"
    ) -> MessageEventV1 {
        event(
            .messageStart,
            seq: seq,
            revision: revision,
            payload: .messageStart(message(
                revision: revision,
                eventSeq: seq,
                conversationID: conversationID,
                messageID: messageID
            )),
            eventID: eventID,
            conversationID: conversationID,
            messageID: messageID
        )
    }

    private func blockStartEvent(
        seq: Int,
        revision: Int,
        block: MessageBlockV1,
        eventID: String? = nil
    ) -> MessageEventV1 {
        event(.blockStart, seq: seq, revision: revision,
              payload: .blockStart(block), eventID: eventID)
    }

    private func deltaEvent(
        seq: Int,
        revision: Int,
        blockID: String = "msg-1:text:0",
        blockRevision: Int,
        appendText: String,
        eventID: String? = nil
    ) -> MessageEventV1 {
        event(
            .blockDelta,
            seq: seq,
            revision: revision,
            payload: .blockDelta(MessageBlockDeltaV1(
                blockID: blockID,
                revision: blockRevision,
                appendText: appendText
            )),
            eventID: eventID
        )
    }

    private func blockCompleteEvent(
        seq: Int,
        revision: Int,
        block: MessageBlockV1,
        eventID: String? = nil
    ) -> MessageEventV1 {
        event(.blockComplete, seq: seq, revision: revision,
              payload: .blockComplete(block), eventID: eventID)
    }

    private func completeEvent(
        seq: Int,
        revision: Int,
        blocks: [MessageBlockV1],
        eventID: String? = nil
    ) -> MessageEventV1 {
        event(
            .messageComplete,
            seq: seq,
            revision: revision,
            payload: .messageComplete(message(
                revision: revision,
                eventSeq: seq,
                status: .complete,
                blocks: blocks
            )),
            eventID: eventID
        )
    }

    private func errorEvent(
        seq: Int,
        revision: Int,
        status: MessageStatusV1 = .error,
        code: String = "boom",
        retryable: Bool = true,
        blocks: [MessageBlockV1],
        eventID: String? = nil
    ) -> MessageEventV1 {
        event(
            .messageError,
            seq: seq,
            revision: revision,
            payload: .messageError(
                message: message(revision: revision, eventSeq: seq, status: status, blocks: blocks),
                code: code,
                retryable: retryable
            ),
            eventID: eventID
        )
    }

    // MARK: - Прогон и чтение состояния

    private func makeState() -> MessageStateV1 {
        MessageStateV1(conversationID: "conv-1", messageID: "msg-1")
    }

    @discardableResult
    private func reduce(_ state: inout MessageStateV1, _ events: [MessageEventV1]) -> [MessageEffectV1] {
        var effects: [MessageEffectV1] = []
        for event in events {
            effects += MessageReducerV1.reduce(&state, event: event)
        }
        return effects
    }

    private func text(_ state: MessageStateV1, blockID: String = "msg-1:text:0") -> String? {
        state.message?.blocks.first(where: { $0.blockID == blockID })?.content
    }

    private func streamingState(text: String) -> MessageStateV1 {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "First"),
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: text),
        ])
        XCTAssertEqual(self.text(state), "First" + text)
        return state
    }

    // MARK: - Обычный жизненный цикл

    func testOrdinaryLifecycleStreamsThenReplacesWithCompleteSnapshot() {
        var state = makeState()
        XCTAssertEqual(state.lastSequence, 0)
        XCTAssertNil(state.message)

        XCTAssertEqual(reduce(&state, [startEvent()]), [])
        XCTAssertEqual(state.lastSequence, 1)
        XCTAssertEqual(state.message?.status, .streaming)
        XCTAssertEqual(state.message?.revision, 1)

        XCTAssertEqual(reduce(&state, [
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ]), [])
        XCTAssertEqual(state.message?.blocks.count, 1)
        XCTAssertEqual(state.message?.revision, 2)
        XCTAssertEqual(state.message?.eventSeq, 2)

        reduce(&state, [
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "Hello "),
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "world"),
        ])
        XCTAssertEqual(text(state), "Hello world")
        XCTAssertEqual(state.lastSequence, 4)

        // Блок закрывается раньше сообщения: само сообщение ещё streaming.
        reduce(&state, [
            blockCompleteEvent(
                seq: 5,
                revision: 5,
                block: textBlock(revision: 4, content: "Hello world", status: .complete)
            ),
        ])
        XCTAssertEqual(state.message?.status, .streaming)
        XCTAssertEqual(state.message?.blocks.first?.status, .complete)

        let final = textBlock(revision: 4, content: "Hello world", status: .complete)
        reduce(&state, [completeEvent(seq: 6, revision: 6, blocks: [final])])
        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertEqual(state.lastSequence, 6)
        XCTAssertTrue(state.isTerminal)

        // Поздняя дельта терминального сообщения ничего не меняет.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 7, revision: 7, blockRevision: 5, appendText: "!"),
        ]), [])
        XCTAssertEqual(text(state), "Hello world")
    }

    // MARK: - Markdown сохраняется дословно

    func testMarkdownIsKeptVerbatim() {
        let original = "**bold** и `code`, строка\n| a | b |\n| - | - |"
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: original),
        ])

        // Текст сервера не переразбирается и не нормализуется.
        XCTAssertEqual(text(state), original)

        reduce(&state, [
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: " !"),
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: " ?"),
        ])
        XCTAssertEqual(text(state), original + " ! ?")
        XCTAssertEqual(state.message?.blocks.first?.format, "markdown")
        XCTAssertEqual(state.message?.blocks.first?.type, "text")
    }

    func testAuthoritativeCorrectedFinalReplacesStreamedText() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "Helo"),
        ])
        XCTAssertEqual(text(state), "Helo")

        let corrected = textBlock(revision: 6, content: "Hello, исправлено", status: .complete)
        reduce(&state, [completeEvent(seq: 4, revision: 4, blocks: [corrected])])
        XCTAssertEqual(text(state), "Hello, исправлено")
        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertEqual(state.message?.blocks.count, 1)
    }

    // MARK: - Отмена и ошибка

    func testCancelKeepsPartialTextAndIgnoresLateDelta() {
        var partial = streamingState(text: " partial")
        let cancelled = textBlock(revision: 4, content: "First partial", status: .complete)
        reduce(&partial, [
            errorEvent(seq: 5, revision: 5, status: .cancelled, code: "cancelled",
                       retryable: false, blocks: [cancelled]),
        ])

        XCTAssertEqual(partial.message?.status, .cancelled)
        XCTAssertEqual(text(partial), "First partial")
        XCTAssertEqual(partial.lastErrorCode, "cancelled")
        XCTAssertEqual(partial.retryable, false)
        XCTAssertTrue(partial.isTerminal)
        XCTAssertEqual(partial.buffer.count, 0)

        XCTAssertEqual(reduce(&partial, [
            deltaEvent(seq: 6, revision: 6, blockRevision: 5, appendText: " late"),
        ]), [])
        XCTAssertEqual(text(partial), "First partial")
    }

    func testErrorKeepsPartialTextAndErrorMetadata() {
        var state = streamingState(text: "")
        let partial = textBlock(revision: 3, content: "First", status: .complete)
        reduce(&state, [
            errorEvent(seq: 5, revision: 5, code: "upstream_timeout",
                       retryable: true, blocks: [partial]),
        ])
        XCTAssertEqual(state.message?.status, .error)
        XCTAssertEqual(text(state), "First")
        XCTAssertEqual(state.lastErrorCode, "upstream_timeout")
        XCTAssertEqual(state.retryable, true)

        XCTAssertEqual(reduce(&state, [
            blockStartEvent(seq: 6, revision: 6, block: textBlock(id: "late", revision: 1)),
        ]), [])
        XCTAssertEqual(state.message?.blocks.count, 1)
    }

    // MARK: - Дубликаты

    func testDuplicateEventDoesNotDoubleContent() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ])

        let delta = deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "ab")
        XCTAssertEqual(MessageReducerV1.reduce(&state, event: delta), [])
        // Тот же seq и тот же event_id — повтор, payload не применяется.
        XCTAssertEqual(MessageReducerV1.reduce(&state, event: delta), [])
        XCTAssertEqual(text(state), "ab")
        XCTAssertEqual(state.message?.blocks.count, 1)
    }

    /// Повторный `block.start` для уже начатого блока — нарушение (§4),
    /// даже если ревизия блока не выросла: текст не портим, уходим за снимком.
    func testRepeatedBlockStartWithSameRevisionRequestsSnapshot() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "ab"),
        ])

        XCTAssertEqual(reduce(&state, [
            blockStartEvent(seq: 4, revision: 4, block: textBlock(revision: 1, content: "junk")),
        ]), [.requestSnapshot])

        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(text(state), "ab")
        XCTAssertEqual(state.message?.blocks.count, 1)
    }

    // MARK: - Подписка в середине хода

    /// Телефон подписался, когда ответ уже шёл: первых позиций он не видел.
    /// Это не дыра — точка входа одна, текст дописывается дальше.
    func testLateJoinMidTurnDrawsStreamingText() {
        var state = makeState()

        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 8, revision: 8, blockRevision: 7, appendText: "Прод"),
        ]), [])

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertNil(state.replayRequestedAfter)
        XCTAssertEqual(state.lastSequence, 8)
        XCTAssertEqual(state.message?.status, .streaming)
        XCTAssertEqual(text(state), "Прод")

        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 9, revision: 9, blockRevision: 8, appendText: "олжение"),
        ]), [])
        XCTAssertEqual(text(state), "Продолжение")
    }

    /// `message.start` в середине хода — тоже точка входа, а не дыра.
    func testLateJoinAcceptsMessageStartMidTurn() {
        var state = makeState()

        XCTAssertEqual(reduce(&state, [
            startEvent(seq: 8, revision: 8),
            blockStartEvent(seq: 9, revision: 9, block: textBlock()),
            deltaEvent(seq: 10, revision: 10, blockRevision: 2, appendText: "Ответ"),
        ]), [])

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertEqual(text(state), "Ответ")
        XCTAssertEqual(state.lastSequence, 10)
    }

    // MARK: - Порядок, replay и дренаж

    func testOutOfOrderGapRequestsReplayThenDrains() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ])

        // seq=4 приходит раньше seq=3: это дыра, текст пока не продвигается.
        let late = deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "C")
        XCTAssertEqual(reduce(&state, [late]), [.requestReplay(after: 2)])
        XCTAssertEqual(state.buffer.count, 1)
        XCTAssertEqual(text(state), "")
        XCTAssertEqual(state.replayRequestedAfter, 2)

        // Второе отложенное событие той же дыры не повторяет запрос replay.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: "D", eventID: "evt-5"),
        ]), [])
        XCTAssertEqual(state.buffer.count, 2)

        // Точный следующий закрывает дыру, затем дренаж применяет 4 и 5.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "B"),
        ]), [])
        XCTAssertEqual(text(state), "BCD")
        XCTAssertEqual(state.lastSequence, 5)
        XCTAssertEqual(state.buffer.count, 0)
        XCTAssertNil(state.replayRequestedAfter)
    }

    func testReplayIsRequestedAgainForNewGapAfterPrefixAdvanced() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "A"),
        ])
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: "C"),
        ]), [.requestReplay(after: 3)])

        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "B"),
        ]), [])
        XCTAssertEqual(text(state), "ABC")
        XCTAssertEqual(state.lastSequence, 5)

        // Новая дыра после продвинутого префикса — новый replay от новой точки.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 7, revision: 7, blockRevision: 6, appendText: "E"),
        ]), [.requestReplay(after: 5)])
    }

    // MARK: - Дыра, конфликт, переполнение

    func testConflictAndOverflowRequireSnapshotAndKeepDisplayedText() {
        var conflicted = streamingState(text: " shown")
        XCTAssertEqual(conflicted.lastSequence, 4)
        XCTAssertEqual(text(conflicted), "First shown")

        XCTAssertEqual(reduce(&conflicted, [
            deltaEvent(seq: 6, revision: 6, blockRevision: 5, appendText: " held", eventID: "evt-6-a"),
        ]), [.requestReplay(after: 4)])
        XCTAssertEqual(conflicted.buffer.count, 1)

        // Тот же seq с другим event_id — конфликт удержанного события.
        XCTAssertEqual(reduce(&conflicted, [
            deltaEvent(seq: 6, revision: 6, blockRevision: 5, appendText: " other", eventID: "evt-6-b"),
        ]), [.requestSnapshot])
        XCTAssertTrue(conflicted.requiresSnapshot)
        XCTAssertEqual(conflicted.buffer.count, 0)
        XCTAssertNil(conflicted.replayRequestedAfter)
        // Уже показанное сообщение не стирается.
        XCTAssertEqual(text(conflicted), "First shown")
        XCTAssertEqual(conflicted.lastSequence, 4)

        // В режиме восстановления поздние события игнорируются.
        XCTAssertEqual(reduce(&conflicted, [
            deltaEvent(seq: 7, revision: 7, blockRevision: 5, appendText: " x"),
        ]), [])

        // Переполнение буфера на 32 удержанных события.
        var overflowed = streamingState(text: "")
        for seq in 10...(10 + 31) {
            XCTAssertEqual(reduce(&overflowed, [
                deltaEvent(seq: seq, revision: seq, blockRevision: 2, appendText: "x",
                           eventID: "evt-\(seq)"),
            ]), seq == 10 ? [.requestReplay(after: 4)] : [])
        }
        XCTAssertEqual(overflowed.buffer.count, 32)
        XCTAssertEqual(reduce(&overflowed, [
            deltaEvent(seq: 43, revision: 43, blockRevision: 2, appendText: "y", eventID: "evt-43"),
        ]), [.requestSnapshot])
        XCTAssertTrue(overflowed.requiresSnapshot)
        XCTAssertEqual(overflowed.buffer.count, 0)
        XCTAssertEqual(text(overflowed), "First")
    }

    func testExactNextEventConflictingWithPendingSequenceRequiresSnapshot() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ])
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "C", eventID: "evt-4"),
        ]), [.requestReplay(after: 2)])
        XCTAssertEqual(state.buffer.count, 1)

        // seq=3 — точный следующий, но его event_id уже удержан под seq=4.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "B", eventID: "evt-4"),
        ]), [.requestSnapshot])
        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(state.buffer.count, 0)
        XCTAssertEqual(text(state), "")
    }

    // MARK: - Чужая идентичность

    func testForeignConversationOrMessageIsIgnored() {
        var state = streamingState(text: "")
        let before = state

        XCTAssertEqual(MessageReducerV1.reduce(&state, event: startEvent(
            conversationID: "conv-other"
        )), [])
        let foreignMessage = event(
            .blockDelta,
            seq: 5,
            revision: 5,
            payload: .blockDelta(MessageBlockDeltaV1(
                blockID: "msg-1:text:0", revision: 4, appendText: " foreign"
            )),
            messageID: "msg-2"
        )
        XCTAssertEqual(MessageReducerV1.reduce(&state, event: foreignMessage), [])

        // Чужие события не меняют ни последовательность, ни текст, ни буфер.
        XCTAssertEqual(state, before)
    }

    // MARK: - Версии блоков

    func testStaleBlockVersionsDoNotRollBackContent() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ])

        // Повторный start с невыросшей ревизией блока — нарушение (§4):
        // содержимое не откатывается, но состояние уходит за снимком.
        XCTAssertEqual(reduce(&state, [
            blockStartEvent(seq: 3, revision: 3, block: textBlock(revision: 1, content: "WRONG")),
        ]), [.requestSnapshot])
        XCTAssertEqual(text(state), "")
        XCTAssertEqual(state.message?.blocks.count, 1)
        XCTAssertEqual(state.message?.revision, 2)
        state.requiresSnapshot = false
        // Показанный текст не тронут: продолжаем с той же позиции.
        state.lastSequence = 3

        reduce(&state, [
            deltaEvent(seq: 4, revision: 4, blockRevision: 2, appendText: "A"),
        ])
        XCTAssertEqual(text(state), "A")

        // Дельта с ревизией не выше текущей потребляется без повтора текста.
        reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 2, appendText: "B"),
        ])
        XCTAssertEqual(text(state), "A")
        XCTAssertEqual(state.message?.blocks.first?.revision, 2)

        // Старый полный блок не заменяет новый.
        reduce(&state, [
            blockCompleteEvent(seq: 6, revision: 6,
                               block: textBlock(revision: 1, content: "ZZZ", status: .complete)),
        ])
        XCTAssertEqual(text(state), "A")
        XCTAssertEqual(state.message?.blocks.first?.status, .streaming)

        // Более новый полный блок заменяет на прежнем месте.
        reduce(&state, [
            blockCompleteEvent(seq: 7, revision: 7,
                               block: textBlock(revision: 3, content: "A!", status: .complete)),
        ])
        XCTAssertEqual(text(state), "A!")
        XCTAssertEqual(state.message?.blocks.first?.status, .complete)
        XCTAssertEqual(state.message?.blocks.first?.revision, 3)
    }

    // MARK: - Нарушения дельт и ревизии сообщения

    func testDeltaWithVersionGapOrUnknownBlockRequiresSnapshot() {
        func freshStreaming() -> MessageStateV1 {
            var state = makeState()
            reduce(&state, [
                startEvent(),
                blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            ])
            return state
        }

        var versionGap = freshStreaming()
        XCTAssertEqual(reduce(&versionGap, [
            deltaEvent(seq: 3, revision: 3, blockRevision: 3, appendText: "x"),
        ]), [.requestSnapshot])
        XCTAssertEqual(text(versionGap), "")

        var unknownBlock = freshStreaming()
        XCTAssertEqual(reduce(&unknownBlock, [
            deltaEvent(seq: 3, revision: 3, blockID: "missing", blockRevision: 2, appendText: "x"),
        ]), [.requestSnapshot])

        var completeBlock = freshStreaming()
        reduce(&completeBlock, [
            blockCompleteEvent(seq: 3, revision: 3,
                               block: textBlock(revision: 2, content: "", status: .complete)),
        ])
        XCTAssertEqual(reduce(&completeBlock, [
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "x"),
        ]), [.requestSnapshot])
    }

    func testMessageRevisionRollbackRequiresSnapshot() {
        var state = streamingState(text: "")
        XCTAssertEqual(state.message?.revision, 4)

        // Новый seq с невыросшей ревизией сообщения — нарушение контракта.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 4, blockRevision: 4, appendText: "x"),
        ]), [.requestSnapshot])
        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(text(state), "First")
    }

    // MARK: - Ограниченное окно event_id

    func testSeenWindowKeepsOnlyLast256EventIDs() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
        ])

        // seq 3...300 — по одной дельте на событие.
        for seq in 3...300 {
            let effects = reduce(&state, [
                deltaEvent(seq: seq, revision: seq, blockRevision: seq - 1, appendText: "x"),
            ])
            XCTAssertEqual(effects, [], "seq=\(seq)")
        }

        XCTAssertEqual(state.lastSequence, 300)
        XCTAssertEqual(state.seenSequences.count, 256)
        XCTAssertEqual(state.seenOrder.count, 256)
        XCTAssertNil(state.processedSequence(forEventID: "evt-44"))
        XCTAssertEqual(state.processedSequence(forEventID: "evt-45"), 45)
        XCTAssertEqual(state.processedSequence(forEventID: "evt-300"), 300)
        // Вытеснение по порядку поступления, а не по номеру строки.
        XCTAssertEqual(state.seenOrder.first, "evt-45")
        XCTAssertEqual(state.seenOrder.last, "evt-300")

        // Повтор вытесненного события позади позиции не применяется.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 50, revision: 50, blockRevision: 49, appendText: "old"),
        ]), [])
        XCTAssertEqual(text(state)?.hasSuffix("old"), false)
    }

    // MARK: - Снимок как новая база

    func testSnapshotBaselineAndRecoveryThroughNewInit() {
        let finished = textBlock(revision: 4, content: "готово", status: .complete)
        var terminal = MessageStateV1(snapshot: message(
            revision: 5, eventSeq: 5, status: .complete, blocks: [finished]
        ))
        XCTAssertEqual(terminal.lastSequence, 5)
        XCTAssertFalse(terminal.requiresSnapshot)
        XCTAssertEqual(terminal.buffer.count, 0)
        XCTAssertEqual(terminal.message?.status, .complete)
        XCTAssertEqual(MessageReducerV1.reduce(&terminal, event: deltaEvent(
            seq: 6, revision: 6, blockRevision: 5, appendText: " late"
        )), [])
        XCTAssertEqual(terminal.lastSequence, 5)

        // Снимок streaming-сообщения продолжается ровно со следующего seq.
        var resumed = MessageStateV1(snapshot: message(
            revision: 7, eventSeq: 7, blocks: [textBlock(revision: 2, content: "abc")]
        ))
        XCTAssertEqual(resumed.lastSequence, 7)
        XCTAssertEqual(reduce(&resumed, [
            deltaEvent(seq: 8, revision: 8, blockRevision: 3, appendText: "d"),
        ]), [])
        XCTAssertEqual(text(resumed), "abcd")

        // После требования снимка новый init снимает режим восстановления.
        var broken = makeState()
        reduce(&broken, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "x"),
            deltaEvent(seq: 4, revision: 4, blockRevision: 3, appendText: "y", eventID: "evt-conflict"),
        ])
        XCTAssertTrue(broken.requiresSnapshot)

        var recovered = MessageStateV1(snapshot: message(
            revision: 10, eventSeq: 10, blocks: [textBlock(revision: 6, content: "restored")]
        ))
        XCTAssertEqual(recovered.lastSequence, 10)
        XCTAssertFalse(recovered.requiresSnapshot)
        XCTAssertEqual(text(recovered), "restored")
        XCTAssertEqual(reduce(&recovered, [
            deltaEvent(seq: 11, revision: 11, blockRevision: 7, appendText: "!"),
        ]), [])
        XCTAssertEqual(text(recovered), "restored!")
    }

    // MARK: - Неверная пара type/payload

    func testTypePayloadMismatchAndBadSnapshotMetadataRequestSnapshotWithoutCrash() {
        // block.delta с payload полного сообщения.
        var mismatch = makeState()
        reduce(&mismatch, [startEvent()])
        XCTAssertEqual(MessageReducerV1.reduce(&mismatch, event: event(
            .blockDelta,
            seq: 2,
            revision: 2,
            payload: .messageComplete(message(revision: 2, eventSeq: 2, status: .complete))
        )), [.requestSnapshot])
        XCTAssertTrue(mismatch.requiresSnapshot)

        // message.start не с seq=1.
        var lateStart = makeState()
        reduce(&lateStart, [startEvent()])
        XCTAssertEqual(MessageReducerV1.reduce(&lateStart, event: event(
            .messageStart,
            seq: 2,
            revision: 2,
            payload: .messageStart(message(revision: 2, eventSeq: 2))
        )), [.requestSnapshot])

        // message.start с расхождением revision/envelope.
        var badRevision = makeState()
        XCTAssertEqual(MessageReducerV1.reduce(&badRevision, event: event(
            .messageStart,
            seq: 1,
            revision: 2,
            payload: .messageStart(message(revision: 1, eventSeq: 1))
        )), [.requestSnapshot])
        XCTAssertNil(badRevision.message)

        // message.complete, но payload ещё streaming.
        var badComplete = streamingState(text: "")
        XCTAssertEqual(MessageReducerV1.reduce(&badComplete, event: event(
            .messageComplete,
            seq: 5,
            revision: 5,
            payload: .messageComplete(message(revision: 5, eventSeq: 5, status: .streaming))
        )), [.requestSnapshot])

        // message.error, но payload полный.
        var badError = streamingState(text: "")
        XCTAssertEqual(MessageReducerV1.reduce(&badError, event: event(
            .messageError,
            seq: 5,
            revision: 5,
            payload: .messageError(
                message: message(revision: 5, eventSeq: 5, status: .complete),
                code: "x",
                retryable: false
            )
        )), [.requestSnapshot])
        // Показанный текст сохраняется и при отказе снимка.
        XCTAssertEqual(text(badError), "First")
        XCTAssertFalse(badError.requiresSnapshot == false)
    }

    // Actual wire output of server TextMessageStreamV1 at 63faf006.
    // Generated on .110, with two interleaved text blocks and authoritative finals.
    private static let serverStreamWire = #"""
    [{"ending":"complete","events":[{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",1]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":1,"message_revision":1,"type":"message.start","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-complete","revision":1,"event_seq":1,"role":"assistant","status":"streaming","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",2]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":2,"message_revision":2,"type":"block.start","payload":{"block":{"block_id":"text-a","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",3]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":3,"message_revision":3,"type":"block.delta","payload":{"block_id":"text-a","revision":2,"append_text":"# Заголовок\n","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]}]},"chars":13}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",4]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":4,"message_revision":4,"type":"block.delta","payload":{"block_id":"text-a","revision":3,"append_text":"\nПервый 👨‍💻 абзац.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац."}]}]},"chars":33}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",5]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":5,"message_revision":5,"type":"block.start","payload":{"block":{"block_id":"text-b","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",6]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":6,"message_revision":6,"type":"block.delta","payload":{"block_id":"text-b","revision":2,"append_text":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",7]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":7,"message_revision":7,"type":"block.delta","payload":{"block_id":"text-a","revision":4,"append_text":" Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",8]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":8,"message_revision":8,"type":"block.complete","payload":{"block":{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Итог\n\nИсправленный **ответ**.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Итог"}]},{"type":"paragraph","content":[{"type":"text","text":"Исправленный "},{"type":"text","text":"ответ","marks":[{"type":"bold"}]},{"type":"text","text":"."}]}]},"chars":32}]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",9]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":9,"message_revision":9,"type":"block.delta","payload":{"block_id":"text-b","revision":3,"append_text":"\n```"}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",10]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":10,"message_revision":10,"type":"block.complete","payload":{"block":{"block_id":"text-b","revision":4,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1\n```","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":27}]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-complete\",11]","conversation_id":"wire-conversation","message_id":"wire-complete","seq":11,"message_revision":11,"type":"message.complete","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-complete","revision":11,"event_seq":11,"role":"assistant","status":"complete","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Итог\n\nИсправленный **ответ**.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Итог"}]},{"type":"paragraph","content":[{"type":"text","text":"Исправленный "},{"type":"text","text":"ответ","marks":[{"type":"bold"}]},{"type":"text","text":"."}]}]},"chars":32}]},{"block_id":"text-b","revision":4,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1\n```","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":27}]}]}}}],"snapshot":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-complete","revision":11,"event_seq":11,"role":"assistant","status":"complete","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Итог\n\nИсправленный **ответ**.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Итог"}]},{"type":"paragraph","content":[{"type":"text","text":"Исправленный "},{"type":"text","text":"ответ","marks":[{"type":"bold"}]},{"type":"text","text":"."}]}]},"chars":32}]},{"block_id":"text-b","revision":4,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1\n```","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":27}]}]}},{"ending":"error","events":[{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",1]","conversation_id":"wire-conversation","message_id":"wire-error","seq":1,"message_revision":1,"type":"message.start","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-error","revision":1,"event_seq":1,"role":"assistant","status":"streaming","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",2]","conversation_id":"wire-conversation","message_id":"wire-error","seq":2,"message_revision":2,"type":"block.start","payload":{"block":{"block_id":"text-a","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",3]","conversation_id":"wire-conversation","message_id":"wire-error","seq":3,"message_revision":3,"type":"block.delta","payload":{"block_id":"text-a","revision":2,"append_text":"# Заголовок\n","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]}]},"chars":13}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",4]","conversation_id":"wire-conversation","message_id":"wire-error","seq":4,"message_revision":4,"type":"block.delta","payload":{"block_id":"text-a","revision":3,"append_text":"\nПервый 👨‍💻 абзац.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац."}]}]},"chars":33}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",5]","conversation_id":"wire-conversation","message_id":"wire-error","seq":5,"message_revision":5,"type":"block.start","payload":{"block":{"block_id":"text-b","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",6]","conversation_id":"wire-conversation","message_id":"wire-error","seq":6,"message_revision":6,"type":"block.delta","payload":{"block_id":"text-b","revision":2,"append_text":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",7]","conversation_id":"wire-conversation","message_id":"wire-error","seq":7,"message_revision":7,"type":"block.delta","payload":{"block_id":"text-a","revision":4,"append_text":" Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-error\",8]","conversation_id":"wire-conversation","message_id":"wire-error","seq":8,"message_revision":8,"type":"message.error","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-error","revision":8,"event_seq":8,"role":"assistant","status":"error","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Заголовок\n\nПервый 👨‍💻 абзац. Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]},{"block_id":"text-b","revision":3,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}]},"code":"provider_error","retryable":true}}],"snapshot":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-error","revision":8,"event_seq":8,"role":"assistant","status":"error","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Заголовок\n\nПервый 👨‍💻 абзац. Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]},{"block_id":"text-b","revision":3,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}]}},{"ending":"cancelled","events":[{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",1]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":1,"message_revision":1,"type":"message.start","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-cancelled","revision":1,"event_seq":1,"role":"assistant","status":"streaming","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",2]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":2,"message_revision":2,"type":"block.start","payload":{"block":{"block_id":"text-a","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",3]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":3,"message_revision":3,"type":"block.delta","payload":{"block_id":"text-a","revision":2,"append_text":"# Заголовок\n","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]}]},"chars":13}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",4]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":4,"message_revision":4,"type":"block.delta","payload":{"block_id":"text-a","revision":3,"append_text":"\nПервый 👨‍💻 абзац.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац."}]}]},"chars":33}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",5]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":5,"message_revision":5,"type":"block.start","payload":{"block":{"block_id":"text-b","revision":1,"status":"streaming","type":"text","format":"markdown","content":"","render_blocks":[]}}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",6]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":6,"message_revision":6,"type":"block.delta","payload":{"block_id":"text-b","revision":2,"append_text":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",7]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":7,"message_revision":7,"type":"block.delta","payload":{"block_id":"text-a","revision":4,"append_text":" Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]}},{"schema_version":1,"event_id":"[\"chatv1\",\"wire-conversation\",\"wire-cancelled\",8]","conversation_id":"wire-conversation","message_id":"wire-cancelled","seq":8,"message_revision":8,"type":"message.error","payload":{"message":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-cancelled","revision":8,"event_seq":8,"role":"assistant","status":"cancelled","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Заголовок\n\nПервый 👨‍💻 абзац. Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]},{"block_id":"text-b","revision":3,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}]},"code":"user_cancelled","retryable":false}}],"snapshot":{"schema_version":1,"conversation_id":"wire-conversation","message_id":"wire-cancelled","revision":8,"event_seq":8,"role":"assistant","status":"cancelled","origin":{"kind":"assistant","run_id":"run-wire","input_message_id":"input-wire"},"blocks":[{"block_id":"text-a","revision":5,"status":"complete","type":"text","format":"markdown","content":"# Заголовок\n\nПервый 👨‍💻 абзац. Хвост.","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"heading","attrs":{"level":1},"content":[{"type":"text","text":"Заголовок"}]},{"type":"paragraph","content":[{"type":"text","text":"Первый 👨‍💻 абзац. Хвост."}]}]},"chars":40}]},{"block_id":"text-b","revision":3,"status":"complete","type":"text","format":"markdown","content":"```swift\nlet value = 1","render_blocks":[{"type":"doc","doc":{"type":"doc","content":[{"type":"codeBlock","attrs":{"language":"swift"},"content":[{"type":"text","text":"let value = 1"}]}]},"chars":23}]}]}}]
    """#

    func testActualServerStreamsMatchAuthoritativeSnapshotWithDuplicateDelivery() throws {
        let cases = try XCTUnwrap(JSONValue.parse(Self.serverStreamWire).arrayValue)
        XCTAssertEqual(cases.count, 3)
        for item in cases {
            let expected = try XCTUnwrap(ChatMessageV1(json: XCTUnwrap(item["snapshot"])))
            let wireEvents = try XCTUnwrap(item["events"]?.arrayValue)
            var state = MessageStateV1(conversationID: expected.conversationID, messageID: expected.messageID)
            for wire in wireEvents {
                let event = try XCTUnwrap(MessageEventV1(json: wire))
                XCTAssertEqual(MessageReducerV1.reduce(&state, event: event), [])
                let applied = state
                XCTAssertEqual(MessageReducerV1.reduce(&state, event: event), [])
                XCTAssertEqual(state, applied, "duplicate must not append twice")
            }
            XCTAssertEqual(state.message, expected)
            XCTAssertEqual(state.lastSequence, expected.eventSeq)
            XCTAssertTrue(state.isTerminal)
            XCTAssertFalse(state.requiresSnapshot)
            XCTAssertEqual(state.buffer.count, 0)
            if expected.status == .cancelled {
                XCTAssertEqual(state.lastErrorCode, "user_cancelled")
                XCTAssertEqual(state.retryable, false)
            } else if expected.status == .error {
                XCTAssertEqual(state.lastErrorCode, "provider_error")
                XCTAssertEqual(state.retryable, true)
            }
        }
    }

    func testActualServerStreamsRecoverGapAndResumeFromStreamingSnapshot() throws {
        let cases = try XCTUnwrap(JSONValue.parse(Self.serverStreamWire).arrayValue)
        for item in cases {
            let expected = try XCTUnwrap(ChatMessageV1(json: XCTUnwrap(item["snapshot"])))
            let events = try XCTUnwrap(item["events"]?.arrayValue).map {
                try XCTUnwrap(MessageEventV1(json: $0))
            }
            XCTAssertGreaterThan(events.count, 5)
            var state = MessageStateV1(conversationID: expected.conversationID, messageID: expected.messageID)
            XCTAssertEqual(MessageReducerV1.reduce(&state, event: events[0]), [])
            XCTAssertEqual(MessageReducerV1.reduce(&state, event: events[2]), [.requestReplay(after: 1)])
            XCTAssertEqual(MessageReducerV1.reduce(&state, event: events[1]), [])
            XCTAssertEqual(state.lastSequence, 3)
            // Resume from an actual partially assembled server message. Old events are replayed too.
            var resumed = MessageStateV1(snapshot: try XCTUnwrap(state.message))
            for event in events {
                XCTAssertEqual(MessageReducerV1.reduce(&resumed, event: event), [])
            }
            XCTAssertEqual(resumed.message, expected)
            XCTAssertFalse(resumed.requiresSnapshot)
            XCTAssertEqual(resumed.buffer.count, 0)
        }
    }

    // MARK: - Повтор start, дельты после complete и равная ревизия

    /// Повторный `block.start` с БОЛЬШЕЙ ревизией — нарушение (§4):
    /// уходим за снимком, а показанный текст не портим.
    func testRepeatedBlockStartWithHigherRevisionRequestsSnapshotAndKeepsText() {
        var state = streamingState(text: "-end")
        XCTAssertEqual(text(state), "First-end")

        XCTAssertEqual(reduce(&state, [
            blockStartEvent(seq: 5, revision: 5, block: textBlock(revision: 4, content: "Заново")),
        ]), [.requestSnapshot])

        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(text(state), "First-end")
        XCTAssertEqual(state.message?.blocks.count, 1)
    }

    /// Дельта после `block.complete` — нарушение (§4): блок уже закрыт,
    /// дописывать в него нечего, и текст не двоится.
    func testDeltaAfterBlockCompleteRequestsSnapshotAndKeepsText() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "Готово"),
            blockCompleteEvent(seq: 4, revision: 4,
                               block: textBlock(revision: 3, content: "Готово", status: .complete)),
        ])
        XCTAssertEqual(text(state), "Готово")

        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 3, appendText: " ещё"),
        ]), [.requestSnapshot])

        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(text(state), "Готово")
    }

    /// `block.complete` с РАВНОЙ ревизией ничего не меняет: блок уже показан.
    func testBlockCompleteWithEqualRevisionChangesNothing() {
        var state = makeState()
        reduce(&state, [
            startEvent(),
            blockStartEvent(seq: 2, revision: 2, block: textBlock()),
            deltaEvent(seq: 3, revision: 3, blockRevision: 2, appendText: "Ответ"),
        ])
        let revisionBefore = state.message?.blocks.first?.revision

        // Та же ревизия, но другой текст: равная ревизия — не повод заменять.
        let effects = reduce(&state, [
            blockCompleteEvent(seq: 4, revision: 4,
                               block: textBlock(revision: 2, content: "Чужой", status: .complete)),
        ])

        XCTAssertEqual(effects, [])
        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertEqual(text(state), "Ответ")
        XCTAssertEqual(state.message?.blocks.first?.revision, revisionBefore)
        XCTAssertEqual(state.message?.blocks.first?.status, .streaming)
        XCTAssertEqual(state.lastSequence, 4)
    }

    // MARK: - Снимка нет

    /// Ход ещё идёт: отсутствие снимка — ожидание, а не терминальная ошибка.
    func testSnapshotFailureWhileTurnIsOpenWaitsWithoutError() {
        var state = streamingState(text: "-end")
        state.requiresSnapshot = true
        state.replayRequestedAfter = 3

        XCTAssertEqual(MessageReducerV1.snapshotFailed(&state, code: "snapshot_unavailable"), [])

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertNil(state.replayRequestedAfter)
        XCTAssertNil(state.lastErrorCode)
        XCTAssertNil(state.retryable)
        XCTAssertEqual(state.message?.status, .streaming)
        XCTAssertEqual(text(state), "First-end")
        XCTAssertEqual(state.message?.blocks.first?.status, .streaming)
        XCTAssertEqual(state.buffer.count, 0)

        // Живой поток продолжается: следующая позиция принимается.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: "!"),
        ]), [])
        XCTAssertEqual(text(state), "First-end!")
    }

    /// Сообщение уже закрыто на сервере, а текста всё равно не хватает:
    /// только здесь появляется терминальная ошибка с правом повтора.
    func testSnapshotFailureAfterMessageClosedBecomesExplicitError() {
        var state = makeState()
        reduce(&state, [
            completeEvent(seq: 4, revision: 4, blocks: [textBlock(revision: 3, content: "Нача", status: .complete)]),
        ])
        // Восстановление уже шло (дыра была замечена до закрытия).
        state.requiresSnapshot = true

        XCTAssertEqual(MessageReducerV1.snapshotFailed(&state, code: "snapshot_unavailable"), [])

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertEqual(state.lastErrorCode, "snapshot_unavailable")
        XCTAssertEqual(state.retryable, true)
        XCTAssertEqual(state.message?.status, .error)
        XCTAssertEqual(text(state), "Нача")
    }

    /// Без показанного сообщения ставить нечего: ожидание просто снимается.
    func testSnapshotFailureWithoutMessageClearsWaiting() {
        var state = makeState()
        state.requiresSnapshot = true

        MessageReducerV1.snapshotFailed(&state)

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertNil(state.message)
        XCTAssertNil(state.lastErrorCode)
        XCTAssertNil(state.retryable)
    }

    // MARK: - Слияние сохранённой строки с живым сообщением

    /// Закрытая строка не откатывает более длинный живой текст: текст
    /// побеждает по полноте (§4). Статус при этом серверный — ход закрыт,
    /// курсора набора больше нет.
    func testMergeSavedClosedRowKeepsLongerLiveTextAndCloses() {
        var state = streamingState(text: "-end")

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "Fir", status: .complete)]
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertEqual(state.message?.eventSeq, 4)
        XCTAssertEqual(state.message?.revision, 4)
        XCTAssertEqual(text(state), "First-end")
        // Блоки закрыты вместе с сообщением: курсор набора не остаётся вечным.
        XCTAssertEqual(state.message?.blocks.first?.status, .complete)
        XCTAssertFalse(state.requiresSnapshot)

        // Сервер закрыл ход: поздние дельты его не продолжают.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: "!"),
        ]), [])
        XCTAssertEqual(text(state), "First-end")
    }

    /// Главный случай правки: телефон потерял хвост потока (сокет упал, новых
    /// событий нет — дыры не видно), затем перечитал историю. Сохранённая
    /// закрытая строка полнее живого обрывка: побеждает её текст и её статус.
    func testMergeSavedFullerClosedRowWinsOverLiveFragment() {
        var state = streamingState(text: "")

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "First and the lost tail", status: .complete)]
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertEqual(text(state), "First and the lost tail")
        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertEqual(state.message?.blocks.first?.status, .complete)
        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertNil(state.replayRequestedAfter)
        XCTAssertNil(state.lastErrorCode)

        // Закрытое сообщение не продолжается поздними событиями.
        XCTAssertEqual(reduce(&state, [
            deltaEvent(seq: 5, revision: 5, blockRevision: 4, appendText: "?"),
        ]), [])
        XCTAssertEqual(text(state), "First and the lost tail")
    }

    /// Ожидание восстановления закрывается удачей, если строка принесла больше
    /// текста: это не «снимок неполный», а собранный ответ.
    func testMergeSavedFullerRowResolvesWaitingInsteadOfFailing() {
        var state = streamingState(text: "")
        state.requiresSnapshot = true

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "First and more", status: .complete)]
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertNil(state.lastErrorCode)
        XCTAssertNil(state.retryable)
        XCTAssertEqual(text(state), "First and more")
        XCTAssertEqual(state.message?.status, .complete)
    }

    /// Пустое живое сообщение заполняется записью сервера целиком: текст и
    /// статус — от неё.
    func testMergeSavedFillsEmptyLiveMessage() {
        var state = makeState()
        reduce(&state, [startEvent()])

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "Запись", status: .complete)]
        )
        MessageReducerV1.mergeSaved(&state, row: row)

        XCTAssertEqual(text(state), "Запись")
        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertEqual(state.message?.blocks.first?.status, .complete)
        XCTAssertFalse(state.requiresSnapshot)
    }

    /// Прерванный ответ, чья запись сохранена частично, не становится
    /// дописанным после слияния: признак прерывания — серверный.
    func testMergeSavedKeepsPartialMarkFromSavedRow() {
        var state = streamingState(text: "Начало")

        let row = message(
            revision: 2,
            eventSeq: 0,
            status: .cancelled,
            blocks: [textBlock(revision: 2, content: "Начало и ещё", status: .complete)],
            partial: true
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertEqual(state.message?.partial, true)
        XCTAssertEqual(state.message?.status, .cancelled)
        XCTAssertEqual(text(state), "Начало и ещё")
    }

    /// Закрытая строка закрывает и ожидание снимка: серверного текста хватает
    /// по определению, ошибки снимка здесь не бывает (§4).
    func testMergeSavedClosedRowClosesWaitingWithoutError() {
        var state = streamingState(text: "")
        state.requiresSnapshot = true

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "Fir", status: .complete)]
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertEqual(state.message?.status, .complete)
        XCTAssertNil(state.lastErrorCode)
        XCTAssertNil(state.retryable)
        XCTAssertFalse(state.requiresSnapshot)
        XCTAssertEqual(text(state), "First")
    }

    /// Блок размышлений — не текст ответа: его длина не делает живой обрывок
    /// «полнее» сохранённой записи, иначе потерянный хвост не восстановится.
    func testMergeSavedThinkingBlockDoesNotBeatFullerSavedText() {
        var state = MessageStateV1(snapshot: ChatMessageV1(
            conversationID: "conv-1",
            messageID: "msg-1",
            revision: 6,
            eventSeq: 6,
            role: .assistant,
            status: .streaming,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [
                MessageBlockV1(
                    blockID: "msg-1:thinking:0",
                    type: "thinking",
                    revision: 1,
                    status: .complete,
                    kind: .thinking(MessageThinkingV1(content: String(repeating: "рассуждение ", count: 40), collapsed: false))
                ),
                textBlock(revision: 2, content: "Нач", status: .streaming),
            ]
        ))

        let row = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(revision: 1, content: "Начало и конец", status: .complete)]
        )
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [])

        XCTAssertEqual(text(state), "Начало и конец")
        let status: MessageStatusV1? = state.message?.status
        XCTAssertEqual(status, .complete)
    }

    /// Терминальная ошибка снимка не снимает признак «сохранён частично»:
    /// прерванный ответ не становится ни дописанным, ни целым.
    func testSnapshotFailedKeepsPartialMark() {
        var state = MessageStateV1(snapshot: ChatMessageV1(
            conversationID: "conv-1",
            messageID: "msg-1",
            revision: 3,
            eventSeq: 3,
            role: .assistant,
            status: .cancelled,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [textBlock(revision: 1, content: "Обрыв", status: .complete)],
            partial: true
        ))

        _ = MessageReducerV1.snapshotFailed(&state)

        XCTAssertEqual(state.message?.status, .error)
        XCTAssertEqual(state.message?.partial, true)
    }

    /// Строка ещё идёт: ожидание не снимается, снимок запрашивается снова.
    func testMergeSavedStreamingRowKeepsWaiting() {
        var state = streamingState(text: "-end")
        state.requiresSnapshot = true

        let row = message(revision: 1, eventSeq: 0, status: .streaming, blocks: [])
        XCTAssertEqual(MessageReducerV1.mergeSaved(&state, row: row), [.requestSnapshot])

        XCTAssertTrue(state.requiresSnapshot)
        XCTAssertEqual(state.message?.status, .streaming)
        XCTAssertEqual(text(state), "First-end")
    }
}
