import XCTest
import NewChatCore
@testable import TaskFlow

/// Лента нового чата читается из базы, а не из памяти (`ARCHITECTURE-v1.md` §4.1).
///
/// Проверяется слой хранения, на котором живёт экран: черновик живого ответа
/// лежит отдельной строкой, сохранённая строка закрывает его в одной
/// транзакции, окно чтения одно, а наблюдение будит экран тогда и только тогда,
/// когда строки действительно изменились. Порядок ленты не пересчитывается на
/// телефоне: его задаёт база.
@MainActor
final class ChatV1LocalFeedTests: XCTestCase {
    private let conversation = "chat-feed"
    private let messageID = "msg-live"
    private let roleID = "role-1"

    override func setUp() {
        super.setUp()
        try? LocalStore.shared.clearAll()
    }

    override func tearDown() {
        try? LocalStore.shared.clearAll()
        super.tearDown()
    }

    // MARK: - Вспомогательное

    private func draft(text: String, messageID: String? = nil) -> Data {
        ChatMessageV1(
            conversationID: conversation,
            messageID: messageID ?? self.messageID,
            revision: 1,
            eventSeq: 1,
            role: .assistant,
            status: .streaming,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [
                MessageBlockV1(
                    blockID: "blk-1",
                    revision: 1,
                    status: .streaming,
                    text: text
                )
            ]
        ).jsonData
    }

    private func savedRow(id: String, text: String, sequence: Int) -> [String: Any] {
        [
            "id": id,
            "chat_id": conversation,
            "from_user_id": roleID,
            "text": text,
            "kind": "reply",
            "event_seq": 0,
            "sequence": sequence
        ]
    }

    private func writeSaved(_ rows: [[String: Any]]) throws {
        let payload = try JSONSerialization.data(withJSONObject: ["messages": rows])
        try LocalStore.shared.upsertMessages(chatID: conversation, payload: payload)
    }

    private func feed(limit: Int = LocalStore.defaultMessageWindow) throws -> [LocalStore.FeedRow] {
        try LocalStore.shared.v1FeedNow(chatID: conversation, limit: limit)
    }

    private func messages(_ rows: [LocalStore.FeedRow]) -> [ChatMessageV1] {
        ChatV1Feed.messages(from: rows, chatID: conversation, roleMemberIDs: [roleID])
    }

    // MARK: - Черновик в ленте

    func testDraftAppearsInFeed() throws {
        try writeSaved([
            savedRow(id: "msg-q1", text: "Вопрос", sequence: 1)
        ])
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Живой ответ")
        )

        let rows = try feed()
        XCTAssertEqual(rows.map(\.id), ["msg-q1", messageID])
        XCTAssertEqual(rows.last?.isDraft, true)

        let shown = messages(rows)
        XCTAssertEqual(shown.map(\.messageID), ["msg-q1", messageID])
        XCTAssertEqual(shown.last?.blocks.first?.content, "Живой ответ")
        XCTAssertEqual(shown.last?.status, .streaming)
    }

    /// Переход черновика в сохранённую строку — одной транзакцией: строка есть,
    /// черновика нет, дубля в ленте нет.
    func testCommitSavedRemovesDraftAndLeavesOneRow() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Половина отве")
        )
        XCTAssertEqual(try feed().count, 1)

        let payload = try JSONSerialization.data(
            withJSONObject: savedRow(id: messageID, text: "Ответ целиком", sequence: 4)
        )
        try LocalStore.shared.commitSaved(chatID: conversation, payload: payload)

        let rows = try feed()
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.id, messageID)
        XCTAssertEqual(rows.first?.isDraft, false)
        XCTAssertEqual(try LocalStore.shared.v1Drafts(chatID: conversation).count, 0)
        XCTAssertEqual(messages(rows).first?.blocks.first?.content, "Ответ целиком")
        XCTAssertEqual(messages(rows).first?.status, .complete)
    }

    /// Та же строка, пришедшая страницей истории, а не одиночным телом:
    /// общий upsert-путь закрывает черновик так же.
    func testHistoryPageAlsoClosesDraft() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Живой")
        )
        try writeSaved([
            savedRow(id: "msg-q1", text: "Вопрос", sequence: 1),
            savedRow(id: messageID, text: "Ответ", sequence: 2)
        ])

        let rows = try feed()
        XCTAssertEqual(rows.map(\.id), ["msg-q1", messageID])
        XCTAssertEqual(rows.filter(\.isDraft).count, 0)
    }

    // MARK: - Окно чтения

    func testWindowOverThirtyKeepsDraftAtTheEnd() throws {
        let rows = (1...35).map { savedRow(id: "msg-\($0)", text: "Строка \($0)", sequence: $0) }
        try writeSaved(rows)
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Хвост")
        )

        let window = try feed()
        let saved = window.filter { !$0.isDraft }
        XCTAssertEqual(saved.count, LocalStore.defaultMessageWindow)
        XCTAssertEqual(saved.first?.id, "msg-6")
        XCTAssertEqual(window.last?.id, messageID)
        XCTAssertEqual(window.last?.isDraft, true)
    }

    /// Черновик, у которого уже есть сохранённая строка, в ленту не попадает —
    /// даже если строка пришла из истории позже черновика.
    func testDraftWithSavedRowIsNotShownTwice() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Живой")
        )
        try writeSaved([savedRow(id: messageID, text: "Ответ", sequence: 1)])
        // Черновик вернулся после сохранения (гонка записи дельты).
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Живой хвост")
        )

        let rows = try feed()
        XCTAssertEqual(rows.map(\.id), [messageID])
        XCTAssertEqual(rows.first?.isDraft, false)
    }

    // MARK: - Наблюдение

    func testObservationDeliversDraftWrite() async throws {
        let observation = LocalStore.shared.v1FeedUpdates(chatID: conversation)
        let expected = messageID
        let delivered = expectation(description: "запись черновика разбудила наблюдение")
        let task = Task { @MainActor in
            for try await rows in observation {
                if rows.contains(where: { $0.id == expected }) {
                    delivered.fulfill()
                    return
                }
            }
        }
        // Дать наблюдению подписаться на первое значение.
        try await Task.sleep(for: .milliseconds(100))

        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Дельта")
        )

        await fulfillment(of: [delivered], timeout: 5)
        task.cancel()
    }

    /// Перезапуск посреди хода: текст остаётся в базе, а не в памяти экрана.
    func testRestartMidTurnKeepsText() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Половина ответа")
        )

        // Новый процесс читает ту же базу — ничего не «восстанавливает» в памяти.
        let shown = messages(try feed())
        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(shown.first?.blocks.first?.content, "Половина ответа")
    }

    /// Черновик чужого чата в ленту не попадает.
    func testDraftsOfAnotherChatAreInvisible() throws {
        try LocalStore.shared.upsertV1Draft(
            chatID: "chat-other",
            messageID: "msg-other",
            payload: draft(text: "Чужое", messageID: "msg-other")
        )

        XCTAssertTrue(try feed().isEmpty)
    }
}
