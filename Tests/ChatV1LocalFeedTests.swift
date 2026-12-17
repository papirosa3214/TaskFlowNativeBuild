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

    /// Строка истории в том виде, в каком её шлёт сервер
    /// (`formatChatHistory`): `is_session_marker` он отдаёт всегда, а
    /// `RoleChatMessage` без него не разбирается. Бедная фикстура здесь уже
    /// стоила одного ложного вывода («старый читатель пуст») —
    /// ревью 17.11.2026.
    private func savedRow(id: String, text: String, sequence: Int) -> [String: Any] {
        [
            "id": id,
            "chat_id": conversation,
            "from_user_id": roleID,
            "from_user_name": "Роль ленты",
            "kind": "reply",
            "text": text,
            "is_session_marker": false,
            "sequence": sequence,
            "created_at": "2026-11-17T09:00:00.000Z"
        ]
    }

    private func writeSaved(_ rows: [[String: Any]]) throws {
        let payload = try JSONSerialization.data(withJSONObject: ["messages": rows])
        try LocalStore.shared.upsertMessages(chatID: conversation, payload: payload)
    }

    private func feed(limit: Int = LocalStore.v1MessageWindow) throws -> [LocalStore.FeedRow] {
        try LocalStore.shared.v1FeedNow(chatID: conversation, limit: limit)
    }

    private func messages(_ rows: [LocalStore.FeedRow]) -> [ChatMessageV1] {
        ChatV1Feed.messages(from: rows, chatID: conversation, roleMemberIDs: [roleID])
    }

    // MARK: - Черновик в ленте

    func testBuzzHistoryClearsOnlyItsExactOutgoingDraftAfterTimeout() throws {
        let first = outgoingDraft("local-first")
        let second = outgoingDraft("local-second", failed: true)
        for draft in [first, second] {
            try LocalStore.shared.upsertV1Draft(chatID: conversation, messageID: draft.id, payload: draft.payload())
        }
        var row = savedRow(id: "message-b", text: second.text, sequence: 2)
        row["from_user_id"] = "owner"
        row["client_send_id"] = second.id
        try writeSaved([row])
        XCTAssertEqual(try LocalStore.shared.v1Drafts(chatID: conversation).map(\.messageID), [first.id])

        row["id"] = "message-a"
        row["sequence"] = 1
        row["client_send_id"] = first.id
        try writeSaved([row])
        XCTAssertTrue(try LocalStore.shared.v1Drafts(chatID: conversation).isEmpty)
        XCTAssertEqual(Set(try feed().map(\.id)), Set(["message-a", "message-b"]))
    }

    private func outgoingDraft(_ id: String, failed: Bool = false) -> ChatV1Outgoing {
        .init(id: id, chatID: conversation, text: "Одинаково", attachmentIDs: [],
              mode: "work", executionMode: "chat", model: nil, replyToMessageID: nil,
              userID: "owner", userName: nil, failed: failed)
    }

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

    // MARK: - Окно чтения и догрузка вверх

    /// Окно ленты по умолчанию — страница истории: всё, что история положила
    /// в базу, видно сразу (ревью `73abca3e`, `ARCHITECTURE-v1.md` §4.1).
    func testFeedWindowIsHistoryPage() throws {
        XCTAssertEqual(LocalStore.v1MessageWindow, 200)
        XCTAssertEqual(LocalStore.v1MessageWindow, ChatV1HistoryLoading.pageSize)

        let rows = (1...250).map { savedRow(id: "msg-\($0)", text: "Строка \($0)", sequence: $0) }
        try writeSaved(rows)

        let saved = try feed().filter { !$0.isDraft }
        XCTAssertEqual(saved.count, 200)
        XCTAssertEqual(saved.first?.id, "msg-51")
        XCTAssertEqual(saved.last?.id, "msg-250")
    }

    /// Прокрутка вверх догружает старше по курсору `sequence`: страницы
    /// стыкуются без пропусков и без повторов, а черновик остаётся в конце.
    ///
    /// Читает страницу читатель ленты (`v1OlderMessages`), а не прежний
    /// `messages(beforeSequence:)`: лента и её догрузка — один путь чтения.
    func testPagingUpJoinsPagesWithoutGapsOrDuplicates() async throws {
        let rows = (1...450).map { savedRow(id: "msg-\($0)", text: "Строка \($0)", sequence: $0) }
        try writeSaved(rows)
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Хвост")
        )

        let window = try feed()
        let firstPage = window.filter { !$0.isDraft }
        XCTAssertEqual(firstPage.map(\.id), (251...450).map { "msg-\($0)" })

        let cursor = try XCTUnwrap(firstPage.first?.sequence)
        let older = try await LocalStore.shared.v1OlderMessages(
            chatID: conversation,
            beforeSequence: cursor,
            limit: ChatV1FeedWindow.pageSize
        )
        XCTAssertEqual(older.map(\.id), (51...250).map { "msg-\($0)" })

        // Курсор — самая старая показанная строка, а не граница страницы.
        let oldest = try XCTUnwrap(older.first?.id)
        let last = try await LocalStore.shared.v1OlderMessages(
            chatID: conversation,
            beforeMessageID: oldest,
            limit: ChatV1FeedWindow.pageSize
        )
        XCTAssertEqual(last.map(\.id), (1...50).map { "msg-\($0)" })

        // Дальше истории нет: пустая страница останавливает догрузку.
        XCTAssertTrue(try await LocalStore.shared.v1OlderMessages(
            chatID: conversation,
            beforeSequence: 1,
            limit: ChatV1FeedWindow.pageSize
        ).isEmpty)

        let grown = ChatV1FeedWindow.grown(window: LocalStore.v1MessageWindow, by: older.count)
        XCTAssertEqual(grown, 400)
        let grownWindow = try feed(limit: grown).filter { !$0.isDraft }
        XCTAssertEqual(grownWindow.map(\.id), (51...450).map { "msg-\($0)" })
        XCTAssertEqual(Set(grownWindow.map(\.id)).count, grownWindow.count)
        XCTAssertEqual(try feed(limit: grown).last?.id, messageID)
        XCTAssertEqual(try feed(limit: grown).last?.isDraft, true)
    }

    func testWindowOverThirtyKeepsDraftAtTheEnd() throws {
        let rows = (1...35).map { savedRow(id: "msg-\($0)", text: "Строка \($0)", sequence: $0) }
        try writeSaved(rows)
        try LocalStore.shared.upsertV1Draft(
            chatID: conversation,
            messageID: messageID,
            payload: draft(text: "Хвост")
        )

        let window = try feed(limit: 30)
        let saved = window.filter { !$0.isDraft }
        XCTAssertEqual(saved.count, 30)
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

    /// Запись черновика (раз в 150 мс во время хода) не перечитывает из базы
    /// окно сохранённых строк — меняется одна строка, а не история
    /// (владелец 19.11.2026). Правка сохранённой строки на месте — перечитывает.
    func testDraftWritesDoNotRereadSavedWindow() async throws {
        try writeSaved((1...50).map { savedRow(id: "s\($0)", text: "Строка \($0)", sequence: $0) })
        let observation = LocalStore.shared.v1FeedUpdates(chatID: conversation)
        let lastDraft = expectation(description: "последний черновик дошёл")
        let rewritten = expectation(description: "правка сохранённой строки дошла")
        let task = Task { @MainActor in
            var draftSeen = false
            for try await rows in observation {
                let text = rows.last.map { String(decoding: $0.payload, as: UTF8.self) } ?? ""
                if !draftSeen, text.contains("Дельта 5") { draftSeen = true; lastDraft.fulfill() }
                if rows.first(where: { $0.id == "s3" }).map({ String(decoding: $0.payload, as: UTF8.self).contains("Переписано") }) == true {
                    rewritten.fulfill()
                    return
                }
            }
        }
        try await Task.sleep(for: .milliseconds(150))
        let before = LocalStore.savedWindowReads.value

        for step in 1...5 {
            try LocalStore.shared.upsertV1Draft(
                chatID: conversation, messageID: messageID, payload: draft(text: "Дельта \(step)"))
            try await Task.sleep(for: .milliseconds(30))
        }
        await fulfillment(of: [lastDraft], timeout: 5)
        XCTAssertEqual(LocalStore.savedWindowReads.value, before, "черновик перечитал окно истории")

        try writeSaved([savedRow(id: "s3", text: "Переписано", sequence: 3)])
        await fulfillment(of: [rewritten], timeout: 5)
        XCTAssertGreaterThan(LocalStore.savedWindowReads.value, before)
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
