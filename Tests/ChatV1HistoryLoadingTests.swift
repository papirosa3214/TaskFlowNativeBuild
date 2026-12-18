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

    /// Текстовый блок серверного вида — то, что сервер кладёт в `blocks_v1`
    /// для обычной реплики. В тестах он строится из `text` аргумента, чтобы
    /// старые проверки оставались про своё, а не про тело блока.
    private func textBlock(_ id: String, _ text: String) -> String {
        "{\"block_id\":\"\(id):text:0\",\"type\":\"text\",\"format\":\"markdown\","
            + "\"revision\":1,\"status\":\"complete\",\"content\":\(text)}"
    }

    /// `blocks` — значение `blocks_v1` целиком (`[...]`, `null`, `{...}`).
    /// По умолчанию — один текстовый блок из `text`: сервер `blocks_v1` отдаёт
    /// всегда, и строка прежней формы здесь уже не запасной путь.
    private func row(
        id: String = "msg-1",
        text: String = "\"Ответ\"",
        from: String? = nil,
        kind: String? = "assistant",
        blocks: String? = nil,
        extra: String = ""
    ) -> String {
        var fields: [String] = [
            "\"id\":\"\(id)\"",
            "\"chat_id\":\"\(chatID)\"",
            "\"text\":\(text)",
            "\"kind\":\(kind.map { "\"\($0)\"" } ?? "null")"
        ]
        if let from { fields.append("\"from_user_id\":\"\(from)\"") }
        fields.append("\"blocks_v1\":\(blocks ?? "[\(textBlock(id, text))]")")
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

    // MARK: - Блоки из blocks_v1

    /// Источник блоков — только `blocks_v1` настоящим декодером ядра: тип,
    /// порядок, ID и нагрузка сохраняются, а сырой `text` строки и прежние
    /// `blocks` на раскладку не влияют.
    func testBlocksV1WinOverStoredTextAndLegacyBlocks() throws {
        let blocks = """
        [{\"block_id\":\"b-text\",\"type\":\"text\",\"format\":\"markdown\",\"revision\":2,\"status\":\"complete\",\"content\":\"Из blocks_v1\"},\
        \
        {\"block_id\":\"b-widget\",\"type\":\"widget\",\"revision\":1,\"status\":\"complete\",\
        \"component\":\"checklist\",\"props\":{\"title\":\"Список\"}},\
        \
        {\"block_id\":\"b-html\",\"type\":\"html\",\"revision\":1,\"status\":\"complete\",\
        \"html\":\"<p>Страница</p>\"}]
        """
        let legacy = "\"blocks\":[{\"block_id\":\"old\",\"type\":\"table\",\"revision\":1,"
            + "\"status\":\"complete\",\"header\":[\"а\"],\"rows\":[[\"б\"]]}]"
        let stored = row(text: "\"Сырой текст строки\"", blocks: blocks, extra: legacy)
        let message = try XCTUnwrap(try decode(stored).first)

        XCTAssertEqual(message.blocks.map(\.blockID), ["b-text", "b-widget", "b-html"])
        XCTAssertEqual(message.blocks.map(\.type), ["text", "widget", "html"])
        XCTAssertEqual(message.blocks.map(\.revision), [2, 1, 1])
        XCTAssertEqual(message.blocks[0].content, "Из blocks_v1")
        XCTAssertNil(message.blocks[0].data)
        guard case let .widget(widget) = message.blocks[1].kind else {
            return XCTFail("виджет должен остаться виджетом")
        }
        XCTAssertEqual(widget.component, "checklist")
        XCTAssertEqual(widget.props, .object(["title": .string("Список")]))
        guard case let .html(html) = message.blocks[2].kind else {
            return XCTFail("страница должна остаться страницей")
        }
        XCTAssertEqual(html.html, "<p>Страница</p>")

        // Тот же результат у сохранённой строки из базы: разбор один.
        let storedMessage = try XCTUnwrap(
            ChatV1HistoryLoading.message(
                fromStoredPayload: Data(stored.utf8),
                chatID: chatID,
                roleMemberIDs: [roleID]
            )
        )
        XCTAssertEqual(storedMessage.blocks, message.blocks)
    }

    /// `blocks_v1` без ключа — ошибка разбора: `text` строки запасным путём
    /// не становится.
    func testMissingBlocksV1IsParseError() throws {
        let stored = "{\"id\":\"msg-1\",\"chat_id\":\"\(chatID)\",\"text\":\"Ответ\",\"kind\":\"assistant\"}"

        XCTAssertThrowsError(try decode(stored))
        XCTAssertNil(
            ChatV1HistoryLoading.message(
                fromStoredPayload: Data(stored.utf8),
                chatID: chatID,
                roleMemberIDs: [roleID]
            )
        )
    }

    /// `null` в `blocks_v1` — тоже ошибка разбора, а не пустое сообщение.
    func testNullBlocksV1IsParseError() throws {
        let stored = row(blocks: "null")

        XCTAssertThrowsError(try decode(stored))
        XCTAssertNil(
            ChatV1HistoryLoading.message(
                fromStoredPayload: Data(stored.utf8),
                chatID: chatID,
                roleMemberIDs: [roleID]
            )
        )
    }

    /// Не массив в `blocks_v1` — ошибка разбора.
    func testNonArrayBlocksV1IsParseError() throws {
        XCTAssertThrowsError(try decode(row(blocks: "{\"block_id\":\"b\"}")))
    }

    /// Известный тип без обязательной нагрузки — ошибка разбора, а не
    /// пропущенный блок.
    func testInvalidKnownBlockIsParseError() throws {
        let blocks = "[{\"block_id\":\"b\",\"type\":\"text\",\"revision\":1,\"status\":\"complete\"}]"

        XCTAssertThrowsError(try decode(row(blocks: blocks)))
    }

    /// Пустой `blocks_v1` — корректное пустое сообщение: пузыря нет.
    func testEmptyBlocksV1IsValidEmptyMessage() throws {
        let message = try XCTUnwrap(decode(row(blocks: "[]")).first)

        XCTAssertTrue(message.blocks.isEmpty)
        XCTAssertEqual(message.status, .complete)
    }

    /// Незнакомый тип принимает ядро: блок остаётся с нагрузкой, но текста у
    /// него нет — существующий рендерер его не покажет.
    func testUnknownBlockTypeIsKeptButHidden() throws {
        let blocks = "[{\"block_id\":\"b-chart\",\"type\":\"chart\",\"revision\":1,"
            + "\"status\":\"complete\",\"data\":{\"series\":[1,2]}}]"
        let message = try XCTUnwrap(decode(row(blocks: blocks)).first)

        let block = try XCTUnwrap(message.blocks.first)
        XCTAssertEqual(block.type, "chart")
        XCTAssertEqual(block.kind, .unknown(.object(["series": .array([.number(1), .number(2)])])))
        XCTAssertEqual(block.content, "")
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

    // MARK: - Типы полей строки

    /// Присутствующее поле неверного типа — ошибка разбора, а не «поля нет»:
    /// типизированное чтение не подменяет число строкой, а строку флагом.
    /// Молчаливая потеря типа отдала бы экрану выдуманный статус ответа.
    func testWrongFieldTypesAreParseErrors() throws {
        let cases: [(field: String, row: String)] = [
            ("stop_reason", row(extra: "\"stop_reason\":1")),
            ("partial", row(extra: "\"partial\":\"true\"")),
            ("event_seq", row(extra: "\"event_seq\":\"17\"")),
            ("chat_id", "{\"id\":\"msg-1\",\"chat_id\":42,\"text\":\"Ответ\","
                + "\"kind\":\"assistant\",\"blocks_v1\":[\(textBlock("msg-1", "\"Ответ\""))]}"),
            ("checklist_state", row(extra: "\"checklist_state\":{\"widget_key\":\"0\"}"))
        ]
        for (field, stored) in cases {
            XCTAssertThrowsError(
                try decode(stored),
                "\(field): присутствующее поле неверного типа должно ломать разбор"
            )
            XCTAssertNil(
                ChatV1HistoryLoading.message(
                    fromStoredPayload: Data(stored.utf8),
                    chatID: chatID,
                    roleMemberIDs: [roleID]
                ),
                "\(field): неверный тип не даёт сообщения"
            )
        }
    }

    /// Объявленный `null` в прежних optional-полях — не ошибка: ключ есть,
    /// значения нет. `chat_id` без значения оставляет чат страницы.
    func testNullOptionalFieldsAreAllowed() throws {
        let stored = "{\"id\":\"msg-1\",\"text\":\"Ответ\",\"kind\":\"assistant\","
            + "\"blocks_v1\":[],\"chat_id\":null,\"stop_reason\":null,"
            + "\"partial\":null,\"event_seq\":null,\"checklist_state\":null}"
        let message = try XCTUnwrap(decode(stored).first)

        XCTAssertEqual(message.conversationID, chatID)
        XCTAssertEqual(message.status, .complete)
        XCTAssertEqual(message.eventSeq, 0)
        XCTAssertFalse(message.partial)
        XCTAssertEqual(ChatV1HistoryLoading.checklistState(fromStoredPayload: Data(stored.utf8)), [])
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

    /// Живой ход не читает окно в 200 строк: это не размер запроса к модели.
    func testLiveRecoveryUsesTailInsteadOfFullWindow() {
        XCTAssertEqual(ChatV1HistoryLoading.pageSize, 200)
        XCTAssertEqual(ChatV1HistoryLoading.savedTailSize, 20)
        XCTAssertEqual(
            ChatV1HistoryLoading.recoveryPageLimit(needsSnapshot: true, isStreaming: true),
            ChatV1HistoryLoading.savedTailSize
        )
        XCTAssertEqual(
            ChatV1HistoryLoading.recoveryPageLimit(needsSnapshot: false, isStreaming: false),
            ChatV1HistoryLoading.savedTailSize
        )
        XCTAssertEqual(
            ChatV1HistoryLoading.recoveryPageLimit(needsSnapshot: true, isStreaming: false),
            ChatV1HistoryLoading.pageSize
        )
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
