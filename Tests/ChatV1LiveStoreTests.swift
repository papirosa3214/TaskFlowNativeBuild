import XCTest
import NewChatCore

/// Живое хранилище чата на ядре v1.
///
/// Проверяется настоящий `ChatV1LiveStore` на настоящих событиях и состоянии
/// `NewChatCore`: порядок и допуск решает редуктор, а хранилище только
/// раскладывает сообщения по идентификатору и повторяет его запросы —
/// снимок и воспроизведение. Ни сети, ни SwiftUI здесь нет.
@MainActor
final class ChatV1LiveStoreTests: XCTestCase {
    // MARK: - Вспомогательное

    private let conversation = "chat-1"
    private let messageID = "msg-1"
    private let blockID = "blk-1"

    private func textBlock(
        content: String,
        revision: Int = 1,
        status: MessageBlockStatusV1 = .streaming
    ) -> MessageBlockV1 {
        MessageBlockV1(
            blockID: blockID,
            revision: revision,
            status: status,
            text: content
        )
    }

    private func message(
        revision: Int,
        eventSeq: Int,
        status: MessageStatusV1,
        blocks: [MessageBlockV1],
        conversationID: String? = nil,
        messageID: String? = nil
    ) -> ChatMessageV1 {
        ChatMessageV1(
            conversationID: conversationID ?? conversation,
            messageID: messageID ?? self.messageID,
            revision: revision,
            eventSeq: eventSeq,
            role: .assistant,
            status: status,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: blocks
        )
    }

    /// Сохранённое сообщение истории: полный блок, терминальный статус,
    /// журнала событий у прежней истории нет — позиция 0.
    private func savedMessage(id: String, role: MessageRoleV1, text: String) -> ChatMessageV1 {
        ChatMessageV1(
            conversationID: conversation,
            messageID: id,
            revision: 1,
            eventSeq: 0,
            role: role,
            status: .complete,
            origin: MessageOriginV1(
                kind: role == .user ? .owner : .assistant,
                runID: nil,
                inputMessageID: nil
            ),
            blocks: [textBlock(content: text, status: .complete)]
        )
    }

    private func event(
        seq: Int,
        revision: Int,
        eventID: String? = nil,
        conversationID: String? = nil,
        messageID: String? = nil,
        type: MessageEventTypeV1,
        payload: MessageEventPayloadV1
    ) -> MessageEventV1 {
        MessageEventV1(
            eventID: eventID ?? "evt-\(seq)",
            conversationID: conversationID ?? conversation,
            messageID: messageID ?? self.messageID,
            seq: seq,
            messageRevision: revision,
            type: type,
            payload: payload
        )
    }

    private func start(
        seq: Int = 1,
        revision: Int = 1,
        eventID: String? = nil,
        conversationID: String? = nil,
        messageID: String? = nil
    ) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            eventID: eventID,
            conversationID: conversationID,
            messageID: messageID,
            type: .messageStart,
            payload: .messageStart(
                message(
                    revision: revision,
                    eventSeq: seq,
                    status: .streaming,
                    blocks: [],
                    conversationID: conversationID,
                    messageID: messageID
                )
            )
        )
    }

    private func blockStart(seq: Int, revision: Int) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            type: .blockStart,
            payload: .blockStart(textBlock(content: ""))
        )
    }

    private func delta(
        seq: Int,
        revision: Int,
        blockRevision: Int,
        text: String,
        messageID: String? = nil
    ) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            messageID: messageID,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: blockID, revision: blockRevision, appendText: text)
            )
        )
    }

    private func complete(
        seq: Int,
        revision: Int,
        content: String,
        messageID: String? = nil
    ) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            messageID: messageID,
            type: .messageComplete,
            payload: .messageComplete(
                message(
                    revision: revision,
                    eventSeq: seq,
                    status: .complete,
                    blocks: [textBlock(content: content, revision: revision, status: .complete)],
                    messageID: messageID
                )
            )
        )
    }

    // MARK: - Проводка редуктора

    func testStreamThroughReducerBuildsOneMessage() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Привет"))
        store.apply(delta(seq: 4, revision: 4, blockRevision: 3, text: " мир"))

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.messageID, messageID)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Привет мир")
        XCTAssertEqual(store.messages.first?.status, .streaming)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
        XCTAssertTrue(store.replayAfterByMessageID.isEmpty)
    }

    func testDuplicateEventChangesNothing() {
        let store = ChatV1LiveStore(conversationID: conversation)
        let repeated = delta(seq: 3, revision: 3, blockRevision: 2, text: "Привет")

        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(repeated)
        store.apply(repeated)

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Привет")
    }

    /// Дыра внутри уже известного сообщения по-прежнему ждёт воспроизведения:
    /// показанный текст не дописывается вслепую.
    func testGapInsideRunningMessageWaitsForReplay() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "На"))

        store.apply(delta(seq: 6, revision: 4, blockRevision: 3, text: "ло"))

        XCTAssertEqual(store.messages.first?.blocks.first?.content, "На")
        XCTAssertEqual(store.replayAfterByMessageID[messageID], 3)
    }

    // MARK: - Терминальное состояние

    func testTerminalMessageIgnoresLateEvents() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Готово"))
        store.apply(complete(seq: 4, revision: 4, content: "Готово"))
        store.apply(delta(seq: 5, revision: 5, blockRevision: 3, text: " лишнее"))

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.status, .complete)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Готово")
    }

    func testBrokenStartFreezesMessageUntilSnapshot() {
        let store = ChatV1LiveStore(conversationID: conversation)

        // Снимок начала не совпадает с конвертом по ревизии: редуктор просит снимок.
        store.apply(
            event(
                seq: 1,
                revision: 7,
                type: .messageStart,
                payload: .messageStart(message(revision: 9, eventSeq: 1, status: .streaming, blocks: []))
            )
        )

        XCTAssertTrue(store.messages.isEmpty)
        XCTAssertTrue(store.snapshotMessageIDs.contains(messageID))

        // До снимка события того же сообщения не применяются.
        store.apply(start(seq: 2, revision: 8))
        XCTAssertTrue(store.messages.isEmpty)
    }

    // MARK: - История и поток

    func testLiveStartDoesNotDuplicateSavedMessage() {
        let store = ChatV1LiveStore(conversationID: conversation)
        let saved = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(content: "Сохранённый ответ", status: .complete)]
        )

        store.apply(saved: [saved])
        store.apply(start())

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.status, .complete)
        XCTAssertEqual(store.messages.first?.revision, 1)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Сохранённый ответ")
    }

    /// Телефон потерял хвост потока (сокет упал, новых событий нет и дыры не
    /// видно), затем перечитал историю: сохранённая закрытая строка полнее
    /// живого обрывка. Побеждает текст строки и её статус — курсор снят, плашки
    /// сбоя снимка нет.
    func testLateSavedRowRestoresLostTailAndClosesMessage() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Живой"))

        let saved = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(content: "Живой ответ целиком", status: .complete)]
        )
        store.apply(saved: [saved])

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Живой ответ целиком")
        XCTAssertEqual(store.messages.first?.status, .complete)
        XCTAssertEqual(store.messages.first?.blocks.first?.status, .complete)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
        XCTAssertTrue(store.replayAfterByMessageID.isEmpty)
        XCTAssertTrue(store.snapshotFailures.isEmpty)
    }

    /// Обратная сторона: закрытая строка короче живого текста не откатывает
    /// его, но закрывает ход — курсор набора не остаётся вечным.
    func testShorterClosedRowKeepsLiveTextAndRemovesCursor() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Живой ответ"))

        let saved = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(content: "Живой", status: .complete)]
        )
        store.apply(saved: [saved])

        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Живой ответ")
        XCTAssertEqual(store.messages.first?.status, .complete)
        XCTAssertEqual(store.messages.first?.blocks.first?.status, .complete)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
    }

    func testForeignConversationIsIgnored() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(start(conversationID: "chat-2"))

        XCTAssertTrue(store.messages.isEmpty)
        XCTAssertNil(store.message(id: messageID))
    }

    func testSavedMessagesKeepServerOrder() {
        let store = ChatV1LiveStore(conversationID: conversation)
        let first = ChatMessageV1(
            conversationID: conversation,
            messageID: "msg-1",
            revision: 1,
            eventSeq: 0,
            role: .user,
            status: .complete,
            origin: MessageOriginV1(kind: .owner, runID: nil, inputMessageID: nil),
            blocks: [textBlock(content: "Вопрос", status: .complete)]
        )
        let second = ChatMessageV1(
            conversationID: conversation,
            messageID: "msg-2",
            revision: 1,
            eventSeq: 0,
            role: .assistant,
            status: .complete,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [textBlock(content: "Ответ", status: .complete)]
        )

        store.apply(saved: [first, second])

        XCTAssertEqual(store.messages.map(\.messageID), ["msg-1", "msg-2"])
    }

    // MARK: - Гонка истории и потока

    /// Свежий ответ пришёл потоком раньше, чем разрешилась загрузка истории.
    /// Ответ не может встать выше вопроса, на который отвечает: прошлое
    /// остаётся выше настоящего независимо от порядка прихода.
    func testFreshAnswerArrivingBeforeHistoryStaysBelowIt() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(start(seq: 1, revision: 1, messageID: "msg-answer"))
        store.apply(saved: [
            savedMessage(id: "msg-question", role: .user, text: "Вопрос"),
            savedMessage(id: "msg-previous", role: .assistant, text: "Прошлый ответ")
        ])

        XCTAssertEqual(
            store.messages.map(\.messageID),
            ["msg-question", "msg-previous", "msg-answer"]
        )
    }

    /// Перечитывание истории не ставит вопрос второй реплики выше уже
    /// показанного ответа: строка живого ответа занимает свою серверную
    /// позицию, а не «где придётся», и пузырь не двоится.
    func testReloadedHistoryKeepsAnswerAboveNextQuestion() {
        let store = ChatV1LiveStore(conversationID: conversation)

        // Первый ответ на вопрос пришёл потоком и уже закрыт.
        store.apply(saved: [savedMessage(id: "msg-q1", role: .user, text: "Вопрос 1")])
        store.apply(start(seq: 1, revision: 1, messageID: "msg-a1"))
        store.apply(complete(seq: 2, revision: 2, content: "Ответ 1", messageID: "msg-a1"))
        XCTAssertEqual(store.messages.map(\.messageID), ["msg-q1", "msg-a1"])

        // Перечитывание истории приносит строки и для живого ответа, и для
        // следующего вопроса.
        store.apply(saved: [
            savedMessage(id: "msg-q1", role: .user, text: "Вопрос 1"),
            savedMessage(id: "msg-a1", role: .assistant, text: "Ответ 1"),
            savedMessage(id: "msg-q2", role: .user, text: "Вопрос 2")
        ])

        XCTAssertEqual(
            store.messages.map(\.messageID),
            ["msg-q1", "msg-a1", "msg-q2"]
        )
        // Строка живого ответа слилась с его пузырём, а не добавила второй.
        XCTAssertEqual(store.messages.count, 3)
        XCTAssertEqual(store.messages[1].status, .complete)
        XCTAssertEqual(store.messages[1].blocks.first?.content, "Ответ 1")
    }

    // MARK: - Подписка в середине хода

    /// Телефон подписался, когда ответ уже печатался: первых позиций он не
    /// видел. Это не дыра и не повод для терминальной ошибки — живой текст
    /// дорисовывается дальше.
    func testLateJoinMidTurnDrawsLiveTextWithoutSnapshot() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(delta(seq: 8, revision: 8, blockRevision: 8, text: "Прод"))

        XCTAssertTrue(store.recoveryMessageIDs.isEmpty)
        XCTAssertTrue(store.snapshotFailures.isEmpty)
        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.status, .streaming)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Прод")

        store.apply(delta(seq: 9, revision: 9, blockRevision: 9, text: "олжение"))

        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Продолжение")
    }

    // MARK: - Снимок и явная ошибка

    /// Ответ ещё идёт, снимка нет: это ожидание, а не терминальная ошибка.
    /// Плашки нет, сообщение остаётся живым, текст продолжает дорисовываться.
    func testFailSnapshotWhileTurnIsOpenWaitsWithoutPlank() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))

        // Дыра в нумерации: редуктор просит воспроизведение/снимок.
        store.apply(delta(seq: 5, revision: 4, blockRevision: 2, text: "ло"))
        XCTAssertTrue(store.recoveryMessageIDs.contains(messageID))

        store.failSnapshot(for: messageID)

        XCTAssertFalse(store.recoveryMessageIDs.contains(messageID))
        XCTAssertFalse(store.snapshotFailures.contains(messageID))
        XCTAssertEqual(store.messages.first?.status, .streaming)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Нача")

        // Живой поток продолжается с пропущенной позиции.
        store.apply(delta(seq: 4, revision: 4, blockRevision: 3, text: "ло"))
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Начало")
    }

    /// Строка истории закрыла сообщение, а текста всё равно не хватает:
    /// только здесь ставится терминальная ошибка с правом повтора.
    func testClosedRowShorterThanLiveClosesWithoutError() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))
        store.apply(delta(seq: 5, revision: 4, blockRevision: 2, text: "ло"))
        XCTAssertTrue(store.recoveryMessageIDs.contains(messageID))

        store.apply(saved: [savedMessage(id: messageID, role: .assistant, text: "Нач")])

        XCTAssertFalse(store.recoveryMessageIDs.contains(messageID))
        XCTAssertFalse(store.snapshotFailures.contains(messageID))
        XCTAssertEqual(store.messages.first?.status, .complete)
        // Неприменённый буфер (дельта после дыры) закрытая строка сбрасывает:
        // текст берётся из показанного и из записи сервера, догадок нет.
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Нача")
        XCTAssertEqual(store.messages.count, 1)
    }

    /// Пришедший снимок снимает и ожидание, и ошибку.
    func testResolvedSnapshotClearsFailureAndShowsFullText() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))
        store.apply(delta(seq: 5, revision: 4, blockRevision: 2, text: "ло"))
        store.apply(saved: [savedMessage(id: messageID, role: .assistant, text: "Нач")])

        store.resolveSnapshot(
            with: message(
                revision: 6,
                eventSeq: 5,
                status: .complete,
                blocks: [textBlock(content: "Начало", status: .complete)]
            )
        )

        XCTAssertFalse(store.snapshotFailures.contains(messageID))
        XCTAssertFalse(store.recoveryMessageIDs.contains(messageID))
        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.status, .complete)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Начало")
    }
}
