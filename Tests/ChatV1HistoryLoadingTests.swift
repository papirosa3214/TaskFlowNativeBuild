import XCTest
import NewChatCore
// В тестовом бандле (`TaskFlowTests`) код приложения приходит модулем — без
// этой строки файл не собирался вовсе (`cannot find 'ChatV1HistoryLoading' in
// scope`). Стенд (`Tools/test_chat_v1_history_loading.py`) компилирует исходники
// напрямую, модуля `TaskFlow` там нет, поэтому импорт под условием.
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Разбор сохранённой истории чата в канонический вид v1.
///
/// Проверяется настоящий `ChatV1HistoryLoading` на телах ответа прежней
/// формы (`GET /chats/:id/messages`): что становится блоком, откуда берётся
/// позиция события и какой статус у сохранённого ответа. Сети здесь нет.
///
/// Страница истории и курсор `before:` проверяются в стенде
/// (`Tools/chatv1_history_page_stand.swift`, запуск —
/// `python3 Tools/test_chat_v1_history_loading.py`): тому слою нужны подмена
/// сетевого клиента и запись в базу, а символов стенда в приложении нет, и
/// файл в этом каталоге ломал сборку тестового таргета (`project.yml:379-383`).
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

    // MARK: - Отметки чек-листа

    /// Отметки приходят в каждой строке истории (`checklist_state`) и читаются
    /// без разбора сообщения: это состояние сервера, а не текст ответа.
    func testChecklistStateIsReadFromStoredRow() {
        let marked = row(
            extra: "\"checklist_state\":[{\"widget_key\":\"0\",\"item_key\":\"a\",\"done\":true},"
                + "{\"widget_key\":\"1\",\"item_key\":\"2\",\"done\":false}]"
        )
        XCTAssertEqual(
            ChatV1HistoryLoading.checklistState(fromStoredPayload: Data(marked.utf8)),
            [
                ChecklistItemState(widgetKey: "0", itemKey: "a", done: true),
                ChecklistItemState(widgetKey: "1", itemKey: "2", done: false)
            ]
        )
        XCTAssertEqual(
            ChatV1HistoryLoading.checklistState(fromStoredPayload: Data(row().utf8)), [],
            "у строки без отметок чек-листа пусто"
        )
    }
}
