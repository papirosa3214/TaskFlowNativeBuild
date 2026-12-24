import XCTest
import NewChatCore

/// Живое хранилище чата на ядре v1.
///
/// Проверяется настоящий `ChatV1LiveStore` на настоящих событиях и состоянии
/// `NewChatCore`: порядок и допуск решает редуктор, а хранилище только
/// применяет его решения — пишет тело черновика в базу и повторяет запросы
/// (снимок и воспроизведение). Своей ленты у хранилища больше нет
/// (`ARCHITECTURE-v1.md` §4.1), поэтому «что видит экран» проверяется телами,
/// записанными в базу. Ни сети, ни SwiftUI здесь нет.
/// Запись в базу вместо памяти: двойник хранилища черновика.
///
/// Это **не** модель базы. Настоящие правила хранения — upsert по `id`,
/// удаление черновика при сохранении, порядок строк — проверяют
/// `Tests/ChatV1LocalFeedTests` (на них нужна база и симулятор) и статический
/// стенд `Tools/test_chatv1_local_db.py`. Здесь проверяется только проводка:
/// какое тело хранилище живого хода отдаёт базе и когда.
final class FakeDraftStore: ChatV1DraftStore {
    private(set) var drafts: [String: Data] = [:]
    private(set) var commits: [Data] = []

    func upsertV1Draft(chatID: String, messageID: String, payload: Data) throws {
        drafts[messageID] = payload
    }

    func deleteV1Draft(messageID: String) throws {
        drafts[messageID] = nil
    }

    func commitSaved(chatID: String, payload: Data) throws {
        commits.append(payload)
        // Двойник повторяет смысл перехода: сохранённая строка снимает черновик
        // с тем же `id` (в базе это одна транзакция).
        if let id = Self.rowID(in: payload) {
            drafts[id] = nil
        }
    }

    /// Тела черновиков в порядке записи — так их увидит лента.
    func feed() -> [ChatMessageV1] {
        drafts.values.compactMap { payload in
            (try? JSONValue.parse(payload)).flatMap(ChatMessageV1.init(json:))
        }
    }

    static func rowID(in payload: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] else {
            return nil
        }
        return object["id"] as? String
    }
}

/// Каждое событие проверки пишется в базу сразу: окно записи в тестах не
/// ждём — 150 мс на событие сделали бы проверки медленными и шумными.
extension ChatV1LiveStore {
    func applyAndFlush(_ event: MessageEventV1) {
        apply(event)
        flushDrafts()
    }
}

@MainActor
final class ChatV1LiveStoreTests: XCTestCase {
    // MARK: - Вспомогательное

    private let conversation = "chat-1"
    private let messageID = "msg-1"
    private let blockID = "blk-1"
    private var drafts = FakeDraftStore()

    override func setUp() {
        super.setUp()
        drafts = FakeDraftStore()
    }

    private func makeStore() -> ChatV1LiveStore {
        ChatV1LiveStore(conversationID: conversation, drafts: drafts)
    }

    /// Лента так, как её увидит экран: тела, записанные в базу.
    private func feed() -> [ChatMessageV1] {
        drafts.feed()
    }

    /// Тело сохранённой строки так, как его присылает сервер.
    private func savedRowJSON(id: String, text: String) -> Data {
        let object: [String: Any] = [
            "id": id,
            "chat_id": conversation,
            "from_user_id": "role-1",
            "text": text,
            "kind": "reply",
            "event_seq": 0
        ]
        return try! JSONSerialization.data(withJSONObject: object)
    }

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
        messageID: String? = nil,
        blockType: String? = nil
    ) -> MessageEventV1 {
        event(
            seq: seq,
            revision: revision,
            messageID: messageID,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: blockID, revision: blockRevision, appendText: text, blockType: blockType)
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


    /// Начало хода и размышление пишутся сразу, без окна 150 мс и без текста.
    func testStartAndThinkingCommitWithoutBatchWindow() throws {
        let store = ChatV1LiveStore(
            conversationID: conversation,
            drafts: drafts,
            writeDelay: .seconds(30)
        )
        store.apply(start())
        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.status, .streaming)
        XCTAssertTrue(ChatV1LiveStore.commitsStreamingImmediately(feed()[0]))

        let thinking = MessageBlockV1(
            blockID: "think-1",
            type: "thinking",
            revision: 1,
            status: .streaming,
            kind: .thinking(MessageThinkingV1(content: "", collapsed: true))
        )
        store.apply(event(seq: 2, revision: 2, type: .blockStart, payload: .blockStart(thinking)))
        XCTAssertEqual(feed().first?.blocks.map(\.type), ["thinking"])
        XCTAssertTrue(ChatV1LiveStore.commitsStreamingImmediately(feed()[0]))

        store.apply(blockStart(seq: 3, revision: 3))
        store.apply(delta(seq: 4, revision: 4, blockRevision: 2, text: "Привет"))
        let live = try XCTUnwrap(store.message(id: messageID))
        XCTAssertFalse(ChatV1LiveStore.commitsStreamingImmediately(live))
        XCTAssertNotEqual(feed().first?.blocks.last?.content, "Привет")
        store.flushDrafts()
        XCTAssertEqual(feed().first?.blocks.last?.content, "Привет")
    }

    func testStreamThroughReducerBuildsOneMessage() {
        let store = makeStore()

        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Привет"))
        store.applyAndFlush(delta(seq: 4, revision: 4, blockRevision: 3, text: " мир"))

        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.messageID, messageID)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Привет мир")
        XCTAssertEqual(feed().first?.status, .streaming)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
        XCTAssertTrue(store.replayAfterByMessageID.isEmpty)
    }


    func testDuplicateEventChangesNothing() {
        let store = makeStore()
        let repeated = delta(seq: 3, revision: 3, blockRevision: 2, text: "Привет")

        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(repeated)
        store.applyAndFlush(repeated)

        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Привет")
    }


    /// Дыра внутри уже известного сообщения по-прежнему ждёт воспроизведения:
    /// показанный текст не дописывается вслепую.
    func testGapInsideRunningMessageWaitsForReplay() {
        let store = makeStore()
        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "На"))

        store.applyAndFlush(delta(seq: 6, revision: 4, blockRevision: 3, text: "ло"))

        XCTAssertEqual(feed().first?.blocks.first?.content, "На")
        XCTAssertEqual(store.replayAfterByMessageID[messageID], 3)
    }


    func testTerminalMessageIgnoresLateEvents() {
        let store = makeStore()

        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Готово"))
        store.applyAndFlush(complete(seq: 4, revision: 4, content: "Готово"))
        store.applyAndFlush(delta(seq: 5, revision: 5, blockRevision: 3, text: " лишнее"))

        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.status, .complete)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Готово")
    }


    func testBrokenStartFreezesMessageUntilSnapshot() {
        let store = makeStore()

        // Снимок начала не совпадает с конвертом по ревизии: редуктор просит снимок.
        store.applyAndFlush(
            event(
                seq: 1,
                revision: 7,
                type: .messageStart,
                payload: .messageStart(message(revision: 9, eventSeq: 1, status: .streaming, blocks: []))
            )
        )

        XCTAssertTrue(feed().isEmpty)
        XCTAssertTrue(store.snapshotMessageIDs.contains(messageID))

        // До снимка события того же сообщения не применяются.
        store.applyAndFlush(start(seq: 2, revision: 8))
        XCTAssertTrue(feed().isEmpty)
    }


    /// Телефон подписался, когда ответ уже печатался: первых позиций он не
    /// видел. Это не дыра и не повод для терминальной ошибки — живой текст
    /// дорисовывается дальше.
    func testLateJoinMidTurnDrawsLiveTextWithoutSnapshot() {
        let store = makeStore()

        store.applyAndFlush(delta(seq: 8, revision: 8, blockRevision: 8, text: "Прод", blockType: "text"))

        XCTAssertTrue(store.recoveryMessageIDs.isEmpty)
        XCTAssertTrue(store.snapshotFailures.isEmpty)
        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.status, .streaming)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Прод")

        store.applyAndFlush(delta(seq: 9, revision: 9, blockRevision: 9, text: "олжение"))

        XCTAssertEqual(feed().first?.blocks.first?.content, "Продолжение")
    }


    /// Ответ ещё идёт, снимка нет: это ожидание, а не терминальная ошибка.
    /// Плашки нет, сообщение остаётся живым, текст продолжает дорисовываться.
    func testFailSnapshotWhileTurnIsOpenWaitsWithoutPlank() {
        let store = makeStore()
        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))

        // Дыра в нумерации: редуктор просит воспроизведение/снимок.
        store.applyAndFlush(delta(seq: 5, revision: 4, blockRevision: 2, text: "ло"))
        XCTAssertTrue(store.recoveryMessageIDs.contains(messageID))

        store.failSnapshot(for: messageID)

        XCTAssertFalse(store.recoveryMessageIDs.contains(messageID))
        XCTAssertFalse(store.snapshotFailures.contains(messageID))
        XCTAssertEqual(feed().first?.status, .streaming)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Нача")

        // Живой поток продолжается с пропущенной позиции.
        store.applyAndFlush(delta(seq: 4, revision: 4, blockRevision: 3, text: "ло"))
        XCTAssertEqual(feed().first?.blocks.first?.content, "Начало")
    }

    // MARK: - Окно записи черновика

    /// Дельты текста не пишутся по одной: в окне оказывается последняя.
    /// Начало хода при этом уже в базе — шаги не ждут первую букву.
    func testDeltasAreBatchedAndLastDeltaWins() {
        let store = makeStore()
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.blocks.first?.content, "")

        store.apply(delta(seq: 3, revision: 3, blockRevision: 2, text: "раз "))
        store.apply(delta(seq: 4, revision: 4, blockRevision: 3, text: "два "))
        store.apply(delta(seq: 5, revision: 5, blockRevision: 4, text: "три"))
        XCTAssertEqual(feed().first?.blocks.first?.content, "")

        store.flushDrafts()
        XCTAssertEqual(feed().count, 1)
        XCTAssertEqual(feed().first?.blocks.first?.content, "раз два три")
    }

    /// Закрытое сообщение пишется сразу, не дожидаясь окна: уход из
    /// приложения сразу после ответа не должен оставить обрывок.
    func testClosedMessageIsWrittenWithoutWaitingTheWindow() {
        let store = makeStore()
        store.apply(start())
        store.apply(blockStart(seq: 2, revision: 2))
        store.apply(complete(seq: 3, revision: 3, content: "Ответ целиком"))

        XCTAssertEqual(feed().first?.status, .complete)
        XCTAssertEqual(feed().first?.blocks.first?.content, "Ответ целиком")
    }

    /// Перезапуск посреди хода: текст не теряется, потому что живёт в базе,
    /// а не в памяти экрана.
    func testRestartMidTurnKeepsText() {
        let store = makeStore()
        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Половина "))
        store.applyAndFlush(delta(seq: 4, revision: 4, blockRevision: 3, text: "ответа"))

        // Экран закрылся и открылся: новое хранилище, та же база.
        let restored = makeStore()
        XCTAssertNil(restored.message(id: messageID))
        XCTAssertEqual(feed().first?.blocks.first?.content, "Половина ответа")
    }

    /// Сохранённая строка заменяет черновик целиком: в базе одна строка, а не
    /// две копии одного сообщения.
    func testCommitSavedReplacesDraftWithoutDuplicate() {
        let store = makeStore()
        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Живой"))
        XCTAssertEqual(feed().count, 1)

        let row = savedRowJSON(id: messageID, text: "Сохранённый ответ")
        XCTAssertNoThrow(try store.commitSaved(row, messageID: messageID))

        XCTAssertEqual(drafts.drafts.count, 0, "черновик закрыт сохранённой строкой")
        XCTAssertEqual(drafts.commits.count, 1)
        XCTAssertEqual(FakeDraftStore.rowID(in: drafts.commits[0]), messageID)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
    }

    /// Снимок восстановил хвост: строка уходит в базу и снимает ожидание.
    func testResolvedSnapshotClearsFailureAndShowsFullText() {
        let store = makeStore()
        store.applyAndFlush(start())
        store.applyAndFlush(blockStart(seq: 2, revision: 2))
        store.applyAndFlush(delta(seq: 3, revision: 3, blockRevision: 2, text: "Нача"))
        store.failSnapshot(for: messageID)
        XCTAssertTrue(store.snapshotFailures.isEmpty)

        let row = savedRowJSON(id: messageID, text: "Начало")
        XCTAssertNoThrow(try store.commitSaved(row, messageID: messageID))

        XCTAssertTrue(store.snapshotFailures.isEmpty)
        XCTAssertTrue(store.snapshotMessageIDs.isEmpty)
        XCTAssertEqual(drafts.commits.count, 1)
        XCTAssertTrue(drafts.drafts.isEmpty)
    }
    func testLiveSnapshotRestoresTypedBlocksAndCannotRollBack() {
        let store = makeStore()
        let thinking = MessageBlockV1(blockID: blockID, type: "thinking", revision: 3,
            status: .streaming, kind: .thinking(.init(content: "internal", collapsed: true)))
        let snapshot = message(revision: 10, eventSeq: 10, status: .streaming, blocks: [thinking])
        XCTAssertTrue(store.restoreLiveSnapshot(snapshot))
        XCTAssertEqual(feed().first?.blocks.first?.kind, thinking.kind)
        store.applyAndFlush(delta(seq: 11, revision: 11, blockRevision: 4, text: " more", blockType: "thinking"))
        XCTAssertEqual(feed().first?.blocks.first?.kind, .thinking(.init(content: "internal more", collapsed: true)))
        XCTAssertFalse(store.restoreLiveSnapshot(snapshot))
        XCTAssertEqual(feed().first?.eventSeq, 11)
        store.apply(complete(seq: 12, revision: 12, content: "public reply"))
        XCTAssertFalse(store.restoreLiveSnapshot(snapshot))
    }

}
