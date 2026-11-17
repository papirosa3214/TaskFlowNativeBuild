import XCTest
import NewChatCore

/// Разбор сохранённой истории чата в канонический вид v1.
///
/// Проверяется настоящий `ChatV1HistoryLoading` на телах ответа прежней
/// формы (`GET /chats/:id/messages`): что становится блоком, откуда берётся
/// позиция события и какой статус у сохранённого ответа. Сети здесь нет.
final class ChatV1HistoryLoadingTests: XCTestCase {
    private let chatID = "chat-1"
    private let roleID = "member-role-1"
    private let ownerID = "user-owner"

    // MARK: - Вспомогательное

    private func data(_ rows: String) -> Data {
        Data("{\"messages\":[\(rows)]}".utf8)
    }

    private func row(
        id: String = "msg-1",
        text: String = "\"Ответ\"",
        from: String? = nil,
        kind: String? = "assistant",
        extra: String = ""
    ) -> String {
        var fields: [String] = [
            "\"id\":\"\(id)\"",
            "\"chat_id\":\"\(chatID)\"",
            "\"text\":\(text)",
            "\"kind\":\(kind.map { "\"\($0)\"" } ?? "null")"
        ]
        if let from { fields.append("\"from_user_id\":\"\(from)\"") }
        if !extra.isEmpty { fields.append(extra) }
        return "{\(fields.joined(separator: ","))}"
    }

    private func decode(_ rows: String) throws -> [ChatMessageV1] {
        try ChatV1HistoryLoading.messages(
            from: data(rows),
            chatID: chatID,
            roleMemberIDs: [roleID]
        )
    }

    // MARK: - Текст и прежние blocks

    /// Текст побеждает прежние `blocks`: второй раскладки на телефоне нет.
    func testTextWinsOverLegacyBlocks() throws {
        let legacyBlocks = """
        \"blocks\":[{\"block_id\":\"b1\",\"type\":\"table\",\"revision\":1,\"status\":\"complete\",\
        \"header\":[\"а\"],\"rows\":[[\"б\"]]}]
        """
        let messages = try decode(row(text: "\"Привет **мир**\"", extra: legacyBlocks))

        XCTAssertEqual(messages.count, 1)
        let message = try XCTUnwrap(messages.first)
        XCTAssertEqual(message.blocks.count, 1)
        let block = try XCTUnwrap(message.blocks.first)
        XCTAssertEqual(block.type, "text")
        XCTAssertEqual(block.format, "markdown")
        XCTAssertEqual(block.content, "Привет **мир**")
        XCTAssertEqual(block.status, .complete)
        XCTAssertEqual(block.blockID, "msg-1:text:0")
    }

    /// Пустая строка не даёт видимого пузыря: блоков нет.
    func testEmptyTextProducesNoBlocks() throws {
        let message = try XCTUnwrap(decode(row(text: "\"\"")).first)

        XCTAssertTrue(message.blocks.isEmpty)
        XCTAssertEqual(message.status, .complete)
    }

    // MARK: - Позиция события

    /// Нумерация чата (`sequence`) — не позиция события: она игнорируется.
    func testChatSequenceIsNotEventPosition() throws {
        let message = try XCTUnwrap(
            decode(row(extra: "\"sequence\":4096")).first
        )

        XCTAssertEqual(message.eventSeq, 0)
    }

    /// `event_seq` строки, если он есть, и есть позиция. `null` → нуля.
    func testEventSeqComesFromRowWhenPresent() throws {
        let withSeq = try XCTUnwrap(decode(row(extra: "\"event_seq\":17")).first)
        XCTAssertEqual(withSeq.eventSeq, 17)

        let withNull = try XCTUnwrap(decode(row(extra: "\"event_seq\":null")).first)
        XCTAssertEqual(withNull.eventSeq, 0)
    }

    // MARK: - Статус

    /// Без причины остановки сохранённый ответ дописан.
    func testMissingStopReasonIsComplete() throws {
        let message = try XCTUnwrap(decode(row()).first)
        XCTAssertEqual(message.status, .complete)
    }

    /// Прерванный владельцем ход — отменён, а не «готово».
    func testOwnerInterruptIsCancelled() throws {
        let message = try XCTUnwrap(decode(row(extra: "\"stop_reason\":\"owner_interrupt\"")).first)
        XCTAssertEqual(message.status, .cancelled)
    }

    /// Остановка по пределу длины — прерывание, а не сбой: прежний разбор
    /// (`ChatMessageInterruption`) тоже даёт для `limit` «Ответ прерван».
    func testLimitIsCancelled() throws {
        let limit = try XCTUnwrap(decode(row(extra: "\"stop_reason\":\"limit\"")).first)
        XCTAssertEqual(limit.status, .cancelled)
    }

    /// Настоящая ошибка хода остаётся ошибкой.
    func testErrorStopReasonIsError() throws {
        let failure = try XCTUnwrap(decode(row(extra: "\"stop_reason\":\"error\"")).first)
        XCTAssertEqual(failure.status, .error)
    }

    /// Признак «сохранён частично» доходит до экрана: без него плашка
    /// прерывания теряет смысл.
    func testPartialIsKeptOnMessage() throws {
        let partial = try XCTUnwrap(decode(row(extra: "\"partial\":true")).first)
        XCTAssertTrue(partial.partial)

        let full = try XCTUnwrap(decode(row()).first)
        XCTAssertFalse(full.partial)
    }

    /// Исчерпанный бюджет — та же остановка, что и вмешательство владельца:
    /// `.cancelled`, а не сбой сервера.
    func testBudgetExhaustedIsCancelled() throws {
        let message = try XCTUnwrap(
            decode(row(extra: "\"stop_reason\":\"budget_exhausted\"")).first
        )
        XCTAssertEqual(message.status, .cancelled)
    }

    /// `partial` без причины остановки — прерывание, а не дописанный ответ:
    /// так же считает прежний путь (`ChatMessageInterruption`).
    func testPartialWithoutStopReasonIsCancelled() throws {
        let message = try XCTUnwrap(decode(row(extra: "\"partial\":true")).first)
        XCTAssertEqual(message.status, .cancelled)
    }

    // MARK: - Автор

    /// Реплика участника-роли — ответ роли, остальное — владелец.
    func testRoleMemberBecomesAssistantAndOtherBecomesOwner() throws {
        let role = try XCTUnwrap(decode(row(id: "msg-1", from: roleID)).first)
        XCTAssertEqual(role.role, .assistant)
        XCTAssertEqual(role.origin.kind, .assistant)

        let owner = try XCTUnwrap(decode(row(id: "msg-2", from: ownerID)).first)
        XCTAssertEqual(owner.role, .user)
        XCTAssertEqual(owner.origin.kind, .owner)
    }

    // MARK: - Снимок одного сообщения

    /// Снимок ищется в той же истории: нашли — сообщение, нет — `nil`,
    /// а не пустой снимок.
    func testSnapshotFindsMessageOrReportsMissing() async throws {
        let body = data(row(id: "msg-1", text: "\"первый\"") + "," + row(id: "msg-2", text: "\"второй\""))

        let found = try await ChatV1HistoryLoading.snapshot(
            messageID: "msg-2",
            chatID: chatID,
            roleMemberIDs: [roleID],
            pageData: { body }
        )
        XCTAssertEqual(found?.messageID, "msg-2")
        XCTAssertEqual(found?.blocks.first?.content, "второй")

        let missing = try await ChatV1HistoryLoading.snapshot(
            messageID: "msg-404",
            chatID: chatID,
            roleMemberIDs: [roleID],
            pageData: { body }
        )
        XCTAssertNil(missing)
    }

    // MARK: - Страница истории и курсор `before:`

    override func setUp() {
        super.setUp()
        APIClient.resetStand()
    }

    override func tearDown() {
        APIClient.resetStand()
        super.tearDown()
    }

    /// Первая страница отдаёт признак сервера «старше окна ещё есть»: именно
    /// с него начинается догрузка вверх, а не с пустой базы.
    func testFirstPageReturnsServerHasMore() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standPage = APIClient.Page(
            data: data(row(id: "msg-201", text: "\"Ответ\"")),
            hasMore: true
        )

        let hasMore = try await ChatV1HistoryLoading.loadAndSave(
            chatID: chatID,
            api: api,
            store: store
        )

        XCTAssertEqual(hasMore, true)
        XCTAssertEqual(store.writes.count, 1, "страница пишется в базу один раз")
        XCTAssertEqual(store.writes.first?.chatID, chatID)
        XCTAssertEqual(APIClient.standCalls.count, 1)
        XCTAssertNil(APIClient.standCalls.first?.before, "первая страница — без курсора")
        XCTAssertEqual(APIClient.standCalls.first?.limit, ChatV1HistoryLoading.pageSize)
    }

    /// Страница старше курсора забирается `before:` и пишется в базу тем же
    /// путём; курсор следующей страницы — самая старая `sequence` ответа.
    func testOlderPageIsRequestedWithCursorAndSaved() async throws {
        let store = LocalStore()
        let api = APIClient()
        let body = data(
            row(id: "msg-51", text: "\"Пятьдесят один\"", extra: "\"sequence\":51")
                + ","
                + row(id: "msg-52", text: "\"Пятьдесят два\"", extra: "\"sequence\":52")
        )
        APIClient.standPage = APIClient.Page(data: body, hasMore: true)

        let facts = try await ChatV1HistoryLoading.loadOlderAndSave(
            chatID: chatID,
            before: 53,
            api: api,
            store: store
        )

        XCTAssertEqual(APIClient.standCalls.first?.before, 53, "курсор уходит на сервер")
        XCTAssertEqual(APIClient.standCalls.first?.limit, ChatV1HistoryLoading.pageSize)
        XCTAssertEqual(facts.rows, 2)
        XCTAssertEqual(facts.oldestSequence, 51)
        XCTAssertEqual(facts.hasMore, true)
        XCTAssertTrue(facts.advanced(before: 53))
        XCTAssertEqual(store.writes.count, 1)
        XCTAssertEqual(store.writes.first?.payload, body, "в базу летит тело сервера как есть")
    }

    /// «Старше нет» от сервера доходит до экрана: конец истории — ответ
    /// сервера, а не пустая локальная страница.
    func testOlderPageKeepsServerNoMore() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standPage = APIClient.Page(
            data: data(row(id: "msg-1", text: "\"Первый\"", extra: "\"sequence\":1")),
            hasMore: false
        )

        let facts = try await ChatV1HistoryLoading.loadOlderAndSave(
            chatID: chatID,
            before: 2,
            api: api,
            store: store
        )

        XCTAssertEqual(facts.hasMore, false)
        XCTAssertEqual(facts.oldestSequence, 1)
    }

    /// Упавшая сеть — ошибка, а не «страница пустая»: экран не объявляет
    /// конец истории из-за таймаута.
    func testNetworkFailureIsAnError() async throws {
        let store = LocalStore()
        let api = APIClient()
        APIClient.standError = URLError(.notConnectedToInternet)

        do {
            _ = try await ChatV1HistoryLoading.loadOlderAndSave(
                chatID: chatID,
                before: 53,
                api: api,
                store: store
            )
            XCTFail("ошибка сети должна дойти до экрана")
        } catch {
            XCTAssertTrue(store.writes.isEmpty)
        }
    }
}
