import XCTest
import NewChatCore

/// Сценарий владельца 19.11.2026: «роль ответила, я написал новое сообщение —
/// оно встало выше ответа; после перезахода порядок верный».
///
/// Почему стенд, а не `Tests/`. Проверка нужна одновременно двум настоящим
/// слоям: базе (`LocalStore` с GRDB) и хранилищу живого хода
/// (`ChatV1LiveStore`). Таргет `TaskFlowTests` собирает каталог `Tests/` целиком
/// и требует симулятора, а здесь ни Xcode, ни симулятор не нужны: файл
/// собирается `Tools/test_chatv1_feed_window.py` вместе с настоящими
/// `LocalDatabase.swift`, `LocalStore.swift` и `ChatV1LiveStore.swift` на
/// временной базе.
///
/// Сеть — шов стенда. Экранную часть шага «конец хода» стенд повторяет ровно
/// так, как её делает экран: перебирает `store.recoveryMessageIDs` и пишет
/// найденную сохранённую строку через `store.commitSaved`. Поэтому проверка
/// ловит настоящую причину: если хранилище после конца хода не просит
/// сохранённую строку, черновик остаётся в хвосте ленты и новый вопрос
/// владельца оказывается выше ответа.
@MainActor
final class ChatV1TurnCloseStandTests: XCTestCase {
    private let chat = "chat-turn-close"
    private let roleID = "role-turn-close"
    private let questionOneID = "msg-q1"
    private let answerID = "msg-live-answer"
    private let questionTwoID = "msg-q2"
    private let blockID = "blk-answer"

    private var store: ChatV1LiveStore!

    override func setUp() {
        super.setUp()
        try? LocalStore.shared.clearAll()
        // Окно записи в стенде не ждём: 150 мс на событие сделали бы проверку
        // медленной и шумной, поэтому каждое событие доводится до базы явно.
        store = ChatV1LiveStore(
            conversationID: chat,
            drafts: LocalStore.shared,
            writeDelay: .zero
        )
    }

    override func tearDown() {
        try? LocalStore.shared.clearAll()
        store = nil
        super.tearDown()
    }

    // MARK: - Вспомогательное

    /// Сохранённая строка в том виде, в каком её шлёт сервер: номер и есть
    /// место в ленте.
    private func savedRow(_ id: String, sequence: Int, fromUserID: String, text: String) -> [String: Any] {
        [
            "id": id,
            "chat_id": chat,
            "from_user_id": fromUserID,
            "from_user_name": fromUserID == roleID ? "Роль стенда" : "Владелец",
            "kind": "reply",
            "text": text,
            "is_session_marker": false,
            "sequence": sequence,
            "created_at": "2026-11-19T09:00:00.000Z",
        ]
    }

    private func save(_ row: [String: Any]) throws {
        let payload = try JSONSerialization.data(withJSONObject: ["messages": [row]])
        try LocalStore.shared.commitSaved(chatID: chat, payload: payload)
    }

    private func answerRow(sequence: Int, text: String = "Ответ роли") -> [String: Any] {
        savedRow(answerID, sequence: sequence, fromUserID: roleID, text: text)
    }

    private func message(
        revision: Int,
        eventSeq: Int,
        status: MessageStatusV1,
        blocks: [MessageBlockV1]
    ) -> ChatMessageV1 {
        ChatMessageV1(
            conversationID: chat,
            messageID: answerID,
            revision: revision,
            eventSeq: eventSeq,
            role: .assistant,
            status: status,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: blocks
        )
    }

    private func textBlock(content: String, revision: Int, status: MessageBlockStatusV1) -> MessageBlockV1 {
        MessageBlockV1(blockID: blockID, revision: revision, status: status, text: content)
    }

    private func event(
        seq: Int,
        revision: Int,
        type: MessageEventTypeV1,
        payload: MessageEventPayloadV1
    ) -> MessageEventV1 {
        MessageEventV1(
            eventID: "evt-\(seq)",
            conversationID: chat,
            messageID: answerID,
            seq: seq,
            messageRevision: revision,
            type: type,
            payload: payload
        )
    }

    private func apply(_ event: MessageEventV1) {
        store.apply(event)
        store.flushDrafts()
    }

    /// Начало живого ответа и первый кусок текста: в базе появляется черновик
    /// с `id` будущей сохранённой строки. Серверного номера у него нет.
    private func startStreamingAnswer() {
        apply(event(
            seq: 1,
            revision: 1,
            type: .messageStart,
            payload: .messageStart(message(revision: 1, eventSeq: 1, status: .streaming, blocks: []))
        ))
        apply(event(
            seq: 2,
            revision: 2,
            type: .blockStart,
            payload: .blockStart(textBlock(content: "", revision: 2, status: .streaming))
        ))
        apply(event(
            seq: 3,
            revision: 3,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: blockID, revision: 3, appendText: "Ответ роли")
            )
        ))
    }

    /// Конец хода: сервер закрыл сообщение и (по контракту) сохранил строку.
    private func finishAnswer() {
        apply(event(
            seq: 4,
            revision: 4,
            type: .messageComplete,
            payload: .messageComplete(message(
                revision: 4,
                eventSeq: 4,
                status: .complete,
                blocks: [textBlock(content: "Ответ роли", revision: 4, status: .complete)]
            ))
        ))
    }

    /// Экранный шаг «закрыть ожидания хранилища сохранёнными строками»:
    /// ровно то, что делает `ChatV1ChatScreen.recoverSnapshot` — строка из
    /// истории пишется тем же `commitSaved`.
    private func adoptSavedRows(_ rows: [String: [String: Any]]) throws -> [String] {
        var adopted: [String] = []
        for messageID in store.recoveryMessageIDs {
            guard let row = rows[messageID] else { continue }
            let payload = try JSONSerialization.data(withJSONObject: ["messages": [row]])
            try store.commitSaved(payload, messageID: messageID)
            adopted.append(messageID)
        }
        return adopted
    }

    private func feed() throws -> [LocalStore.FeedRow] {
        try LocalStore.shared.v1FeedNow(chatID: chat, limit: LocalStore.v1MessageWindow)
    }

    // MARK: - Сценарий бага

    /// Вопрос, ответ, вопрос. Черновик ответа стоит в хвосте (у него номера
    /// нет), владелец успевает написать следующий вопрос, и только потом ход
    /// роли закрывается. Порядок обязан стать серверным: 18, 19, 20.
    func testTurnClosePutsSavedAnswerUnderTheOwnerNextQuestion() throws {
        try save(savedRow(questionOneID, sequence: 18, fromUserID: "owner", text: "Первый вопрос"))
        startStreamingAnswer()

        // Владелец пишет следующий вопрос, пока роль ещё отвечает: строка лёг
        // своим серверным номером сразу.
        try save(savedRow(questionTwoID, sequence: 20, fromUserID: "owner", text: "Второй вопрос"))

        // До конца хода лента честно держит черновик в хвосте — так база и
        // устроена: у черновика номера нет (`LocalStore.fetchFeedWindow`).
        XCTAssertEqual(try feed().map(\.id), [questionOneID, questionTwoID, answerID])
        XCTAssertTrue(try feed().last?.isDraft ?? false)

        // Конец хода: хранилище обязано попросить сохранённую строку ответа.
        finishAnswer()
        let adopted = try adoptSavedRows([answerID: answerRow(sequence: 19)])
        XCTAssertEqual(adopted, [answerID], "конец хода не запросил сохранённую строку ответа")

        let rows = try feed()
        XCTAssertEqual(rows.map(\.id), [questionOneID, answerID, questionTwoID])
        XCTAssertEqual(rows.map(\.sequence), [18, 19, 20])
        XCTAssertFalse(rows.contains { $0.isDraft }, "черновик ответа остался в ленте после записи строки")
    }

    /// Тот же конец хода не просит снимок: у закрывшегося хода строки может
    /// ещё не быть, и это ожидание, а не отказ `snapshot_unavailable`.
    func testTurnCloseIsNotASnapshotRequest() {
        startStreamingAnswer()
        finishAnswer()
        XCTAssertTrue(store.recoveryMessageIDs.contains(answerID))
        // Снимок — это другой путь (`requiresSnapshot` у хранилища): закрывшийся
        // ход его не включает, поэтому экран не ждёт его отсутствие как ошибку.
        XCTAssertFalse(store.snapshotMessageIDs.contains(answerID))
        XCTAssertNil(store.replayAfterByMessageID[answerID])
    }

    /// Запоздавшие события закрытого сообщения не превращаются в очередь
    /// запросов истории: ожидание закрывается один раз.
    func testLateEventAfterCloseDoesNotAskAgain() throws {
        startStreamingAnswer()
        finishAnswer()
        _ = try adoptSavedRows([answerID: answerRow(sequence: 19)])
        XCTAssertTrue(store.recoveryMessageIDs.isEmpty)

        // Событие после закрытия редуктор игнорирует — и запрос не возвращает.
        apply(event(
            seq: 9,
            revision: 9,
            type: .blockDelta,
            payload: .blockDelta(
                MessageBlockDeltaV1(blockID: blockID, revision: 9, appendText: " лишнее")
            )
        ))
        XCTAssertTrue(store.recoveryMessageIDs.isEmpty)
    }
}
