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

    private func delta(seq: Int, revision: Int, blockRevision: Int, text: String) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: blockID, revision: blockRevision, appendText: text)
            )
        )
    }

    private func complete(seq: Int, revision: Int, content: String) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            type: .messageComplete,
            payload: .messageComplete(
                message(
                    revision: revision,
                    eventSeq: seq,
                    status: .complete,
                    blocks: [textBlock(content: content, revision: revision, status: .complete)]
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

    func testOutOfOrderEventWaitsForReplayAndAppliesLater() {
        let store = ChatV1LiveStore(conversationID: conversation)

        // Дыра: пришла дельта третьей позиции без начала сообщения.
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Привет"))
        XCTAssertTrue(store.messages.isEmpty)
        XCTAssertEqual(store.replayAfterByMessageID[messageID], 0)

        // Опоздавшие позиции закрывают дыру: удержанное применяется само.
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Привет")
        XCTAssertNil(store.replayAfterByMessageID[messageID])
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

    func testLateHistoryDoesNotRollBackLiveStream() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Живой"))

        // Та же строка пришла сохранённой — уже показанное не откатывается.
        let saved = message(
            revision: 1,
            eventSeq: 0,
            status: .complete,
            blocks: [textBlock(content: "Сохранённый", status: .complete)]
        )
        store.apply(saved: [saved])

        XCTAssertEqual(store.messages.count, 1)
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Живой")
        XCTAssertEqual(store.messages.first?.status, .streaming)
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

    /// Поток после этого продолжает дописываться в ответ на своём месте.
    func testLiveDeltaAfterLateHistoryUpdatesTheAnswerInPlace() {
        let store = ChatV1LiveStore(conversationID: conversation)

        store.apply(start(seq: 1, revision: 1, messageID: "msg-answer"))
        store.apply(saved: [savedMessage(id: "msg-question", role: .user, text: "Вопрос")])
        store.apply(start(seq: 1, revision: 1))

        XCTAssertEqual(store.messages.map(\.messageID), ["msg-question", "msg-answer", "msg-1"])
        XCTAssertEqual(store.messages.last?.status, .streaming)
    }

    // MARK: - Снимок и явная ошибка

    /// Требование снимка видно экрану, а неудачное восстановление
    /// заканчивается явной ошибкой с правом повтора, а не молчанием.
    func testFailedSnapshotTurnsMessageIntoExplicitError() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))

        // Дыра в нумерации: редуктор просит воспроизведение/снимок.
        store.apply(delta(seq: 5, revision: 4, blockRevision: 2, text: "ло"))
        XCTAssertTrue(store.recoveryMessageIDs.contains(messageID))

        store.failSnapshot(for: messageID)

        XCTAssertFalse(store.recoveryMessageIDs.contains(messageID))
        XCTAssertTrue(store.snapshotFailures.contains(messageID))
        XCTAssertEqual(store.messages.first?.status, .error)
        // Показанный текст не портится, курсор набора снят.
        XCTAssertEqual(store.messages.first?.blocks.first?.content, "Нача")
        XCTAssertEqual(store.messages.first?.blocks.first?.status, .complete)
    }

    /// Пришедший снимок снимает и ожидание, и ошибку.
    func testResolvedSnapshotClearsFailureAndShowsFullText() {
        let store = ChatV1LiveStore(conversationID: conversation)
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(delta(seq: 5, revision: 4, blockRevision: 2, text: "Нача"))
        store.failSnapshot(for: messageID)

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
