import XCTest
import NewChatCore

/// Каноническая сохранённая реплика v1 в `RoleChatMessage`.
///
/// Проверяется настоящий путь: `JSONDecoder` → `RoleChatMessage` (его
/// синтезированное декодирование с ключом `message_v1`) → обёртка
/// `RoleChatMessageV1Payload`, внутри которой настоящий
/// `NewChatCore.ChatMessageV1(json:)` и мост `ChatMessageV1RenderBridge`.
/// Текст, блоки и прочие старые поля реплики при этом не подменяются.
final class RoleChatMessageV1PayloadTests: XCTestCase {
    // MARK: - Вспомогательное

    private func decode(
        _ json: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> RoleChatMessage {
        try JSONDecoder().decode(RoleChatMessage.self, from: Data(json.utf8))
    }

    private func escaped(_ text: String) -> String {
        let data = try! JSONEncoder().encode(text)
        return String(data: data, encoding: .utf8)!
    }

    /// Сохранённое сообщение комнаты роли: обязательные `id`/`text` плюс
    /// необязательные старые поля и необязательное `message_v1`.
    private func chatMessage(
        chatID: String? = "chat-1",
        id: String = "msg-1",
        text: String = "Ответ роли",
        createdAt: String = "2026-11-17T05:00:00.000Z",
        legacyBlocks: String = "[{\"type\":\"doc\",\"doc\":{\"type\":\"doc\",\"content\":[]},\"chars\":9}]",
        messageV1: String? = nil
    ) -> String {
        var fields: [String] = [
            "\"id\": \(escaped(id))",
            "\"text\": \(escaped(text))",
            "\"is_session_marker\": false",
            "\"created_at\": \(escaped(createdAt))",
            "\"from_user_id\": \(escaped("role_dev"))",
        ]
        if let chatID { fields.append("\"chat_id\": \(escaped(chatID))") }
        if !legacyBlocks.isEmpty { fields.append("\"blocks\": \(legacyBlocks)") }
        if let messageV1 { fields.append("\"message_v1\": \(messageV1)") }
        return "{" + fields.joined(separator: ",") + "}"
    }

    private func canonical(
        schema: Int = 1,
        conversation: String = "chat-1",
        messageID: String = "msg-1",
        revision: Int = 1,
        eventSeq: Int = 1,
        role: String = "assistant",
        status: String = "complete",
        blocks: String
    ) -> String {
        """
        {
          "schema_version": \(schema),
          "conversation_id": \(escaped(conversation)),
          "message_id": \(escaped(messageID)),
          "revision": \(revision),
          "event_seq": \(eventSeq),
          "role": "\(role)",
          "status": "\(status)",
          "origin": {"kind": "assistant", "run_id": "run-1", "input_message_id": null},
          "blocks": \(blocks)
        }
        """
    }

    private func textBlock(
        messageID: String = "msg-1",
        revision: Int = 1,
        status: String = "complete",
        content: String,
        render: String = "[]"
    ) -> String {
        """
        {
          "block_id": "\(messageID):text:0",
          "type": "text",
          "revision": \(revision),
          "status": "\(status)",
          "format": "markdown",
          "content": \(escaped(content)),
          "render_blocks": \(render)
        }
        """
    }

    private func textNode(_ text: String) -> JSONValue {
        .object(["type": .string("text"), "text": .string(text)])
    }

    private var emptyDoc: JSONValue {
        .object(["type": .string("doc"), "content": .array([])])
    }

    private var docRender: String {
        "{\"type\":\"doc\",\"doc\":{\"type\":\"doc\",\"content\":[]},\"chars\":7}"
    }
    private var tableRender: String {
        "{\"type\":\"table\",\"header\":[[{\"type\":\"text\",\"text\":\"H\"}]],"
            + "\"align\":[\"leading\"],\"rows\":[[[{\"type\":\"text\",\"text\":\"C\"}]]],\"chars\":2}"
    }
    private var widgetRender: String {
        "{\"type\":\"widget\",\"json\":\"{\\\"title\\\":\\\"Активность\\\"}\"}"
    }

    private func row(
        _ rows: [ChatMessageV1RenderRow],
        block: String = "msg-1:text:0",
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> ChatMessageV1RenderRow {
        try XCTUnwrap(rows.first(where: { $0.id.blockID == block }),
                      "нет строки блока \(block)", file: file, line: line)
    }

    // MARK: - Нет поля или null

    func testMissingMessageV1KeepsLegacyPath() throws {
        let message = try decode(chatMessage())

        XCTAssertNil(message.v1Payload, "без поля message_v1 сообщение идёт прежним путём")
        XCTAssertEqual(message.text, "Ответ роли")
        XCTAssertEqual(message.chatID, "chat-1")
        XCTAssertEqual(message.blocks, [.doc(emptyDoc, chars: 9)])
        XCTAssertEqual(message.createdAt, "2026-11-17T05:00:00.000Z")
    }

    func testNullMessageV1KeepsLegacyPath() throws {
        let message = try decode(chatMessage(messageV1: "null"))

        XCTAssertNil(message.v1Payload, "null — то же отсутствие поля")
        XCTAssertEqual(message.text, "Ответ роли")
    }

    // MARK: - Каноническое сообщение

    func testCanonicalMessageIsDecodedAndRowsAreReady() throws {
        let v1 = canonical(blocks: "[\(textBlock(content: "**Готово.**\n\nВторой абзац", render: "[\(docRender)]"))]")
        let message = try decode(chatMessage(messageV1: v1))

        let payload = try XCTUnwrap(message.v1Payload, "валидное message_v1 должно разобраться")
        XCTAssertNotNil(payload.message)
        XCTAssertEqual(payload.message?.conversationID, "chat-1")
        XCTAssertEqual(payload.message?.messageID, "msg-1")
        XCTAssertEqual(payload.message?.revision, 1)

        let rows = payload.rows(conversationID: "chat-1", messageID: "msg-1")
        XCTAssertEqual(rows.count, 1)
        let one = try row(rows)
        XCTAssertEqual(one.id, .init(conversationID: "chat-1", messageID: "msg-1", blockID: "msg-1:text:0"))
        XCTAssertEqual(one.blockType, "text")
        XCTAssertEqual(one.format, "markdown")
        guard case let .text(content, blocks, isStreaming) = one.payload else {
            return XCTFail("текстовый блок должен дать текстовую строку")
        }
        XCTAssertEqual(content, "**Готово.**\n\nВторой абзац", "Markdown сервера переносится дословно")
        XCTAssertEqual(blocks, [.doc(emptyDoc, chars: 7)])
        XCTAssertFalse(isStreaming)
    }

    func testRowIdentityIsStableWhenTextAndRevisionChange() throws {
        let early = try decode(chatMessage(messageV1: canonical(
            revision: 2, status: "streaming",
            blocks: "[\(textBlock(revision: 2, status: "streaming", content: "начало"))]")))
        let late = try decode(chatMessage(messageV1: canonical(
            revision: 9,
            blocks: "[\(textBlock(revision: 9, content: "начало и продолжение", render: "[\(docRender)]"))]")))

        let earlyRows = try XCTUnwrap(early.v1Payload).rows(conversationID: "chat-1", messageID: "msg-1")
        let lateRows = try XCTUnwrap(late.v1Payload).rows(conversationID: "chat-1", messageID: "msg-1")
        let earlyRow = try row(earlyRows)
        let lateRow = try row(lateRows)

        XCTAssertEqual(earlyRow.id, lateRow.id, "тождество строки — сообщение и блок, а не текст и revision")
        XCTAssertEqual(earlyRow.revision, 2)
        XCTAssertEqual(lateRow.revision, 9)
        guard case let .text(earlyText, _, earlyStreaming) = earlyRow.payload,
              case let .text(lateText, _, lateStreaming) = lateRow.payload else {
            return XCTFail("оба блока текстовые")
        }
        XCTAssertEqual(earlyText, "начало")
        XCTAssertEqual(lateText, "начало и продолжение")
        XCTAssertTrue(earlyStreaming)
        XCTAssertFalse(lateStreaming)
    }

    func testLegacyFieldsAreNotChangedByCanonicalPayload() throws {
        let legacy = "[{\"type\":\"doc\",\"doc\":{\"type\":\"doc\",\"content\":[]},\"chars\":9}]"
        let message = try decode(chatMessage(
            text: "Старый текст", legacyBlocks: legacy,
            messageV1: canonical(blocks: "[\(textBlock(content: "Новый текст"))]")))

        XCTAssertNotNil(message.v1Payload)
        XCTAssertEqual(message.text, "Старый текст", "старое поле text остаётся как было")
        XCTAssertEqual(message.blocks, [.doc(emptyDoc, chars: 9)], "старые blocks остаются как были")
        XCTAssertEqual(message.fromUserID, "role_dev")
    }

    // MARK: - Невалидное поле не ломает реплику

    func testUnsupportedSchemaFallsBack() throws {
        let message = try decode(chatMessage(messageV1: canonical(
            schema: 2, blocks: "[\(textBlock(content: "Текст"))]")))

        // Поле есть, но не разобралось: обёртка без сообщения — экран идёт прежним путём.
        XCTAssertNil(message.v1Payload?.message, "схема не 1 — прежний путь")
        XCTAssertEqual(message.v1Payload?.rows(conversationID: "chat-1", messageID: "msg-1").isEmpty, true)
        XCTAssertEqual(message.text, "Ответ роли")
    }

    func testScalarAndWrongShapesFallBack() throws {
        for value in ["42", "\"короткая строка\"", "[1,2,3]", "true"] {
            let message = try decode(chatMessage(messageV1: value))
            XCTAssertNil(message.v1Payload?.message, "не объект (\(value)) — прежний путь")
            XCTAssertEqual(message.v1Payload?.rows(conversationID: "chat-1", messageID: "msg-1").isEmpty,
                           true, "у неразобранного поля строк нет")
            XCTAssertEqual(message.text, "Ответ роли")
        }
    }

    func testBrokenCanonicalFieldsFallBack() throws {
        // Нет blocks
        let noBlocks = """
        {"schema_version":1,"conversation_id":"chat-1","message_id":"msg-1","revision":1,
         "event_seq":1,"role":"assistant","status":"complete",
         "origin":{"kind":"assistant","run_id":null,"input_message_id":null}}
        """
        // Пустой message_id
        let blankID = canonical(messageID: " ", blocks: "[\(textBlock(content: "Текст"))]")
        // Битый текстовый блок: нет format
        let brokenBlock = canonical(blocks: """
        [{"block_id":"msg-1:text:0","type":"text","revision":1,"status":"complete",
          "content":"Текст","render_blocks":[]}]
        """)
        // Неизвестная роль
        let unknownRole = canonical(role: "robot", blocks: "[\(textBlock(content: "Текст"))]")

        for v1 in [noBlocks, blankID, brokenBlock, unknownRole] {
            let message = try decode(chatMessage(messageV1: v1))
            XCTAssertNil(message.v1Payload?.message,
                         "битые канонические поля — прежний путь, не ошибка реплики")
            XCTAssertEqual(message.v1Payload?.rows(conversationID: "chat-1", messageID: "msg-1").isEmpty, true)
            XCTAssertEqual(message.text, "Ответ роли")
        }
    }

    // MARK: - Чужая идентичность

    func testForeignConversationOrMessageHasNoRows() throws {
        let message = try decode(chatMessage(
            messageV1: canonical(blocks: "[\(textBlock(content: "Текст"))]")))
        let payload = try XCTUnwrap(message.v1Payload)

        XCTAssertEqual(payload.rows(conversationID: "chat-1", messageID: "msg-1").count, 1)
        XCTAssertTrue(payload.rows(conversationID: "chat-2", messageID: "msg-1").isEmpty,
                      "чужой чат — строк нет")
        XCTAssertTrue(payload.rows(conversationID: "chat-1", messageID: "msg-2").isEmpty,
                      "чужое сообщение — строк нет")
        XCTAssertTrue(payload.rows(conversationID: nil, messageID: "msg-1").isEmpty,
                      "без chat_id совпадения нет")
    }

    // MARK: - Готовая разметка и неизвестные блоки

    func testPreparedDocTableWidgetParity() throws {
        let render = "[\(docRender),\(tableRender),\(widgetRender)]"
        let message = try decode(chatMessage(
            messageV1: canonical(blocks: "[\(textBlock(content: "Готово.", render: render))]")))
        let rows = try XCTUnwrap(message.v1Payload).rows(conversationID: "chat-1", messageID: "msg-1")

        guard case let .text(_, blocks, _) = try row(rows).payload else {
            return XCTFail("текстовый блок должен дать текстовую строку")
        }
        XCTAssertEqual(blocks, [
            .doc(emptyDoc, chars: 7),
            .table(header: [.array([textNode("H")])],
                   align: ["leading"],
                   rows: [[.array([textNode("C")])]],
                   chars: 2),
            .widget("{\"title\":\"Активность\"}"),
        ], "готовые блоки сервера проходят без пересборки и в том же порядке")
    }

    func testUnknownCanonicalBlockStaysUnsupportedWithoutHTML() throws {
        let blocks = """
        [{"block_id":"msg-1:chart_v7:0","type":"chart_v7","revision":3,"status":"complete",
          "data":{"series":[1,2,3],"label":"продажи"}}]
        """
        let message = try decode(chatMessage(messageV1: canonical(blocks: blocks)))
        let rows = try XCTUnwrap(message.v1Payload).rows(conversationID: "chat-1", messageID: "msg-1")

        let one = try row(rows, block: "msg-1:chart_v7:0")
        XCTAssertEqual(one.blockType, "chart_v7")
        XCTAssertNil(one.format)
        guard case let .unsupported(type, data) = one.payload else {
            return XCTFail("неизвестный канонический тип — безопасная заглушка")
        }
        XCTAssertEqual(type, "chart_v7")
        XCTAssertEqual(data, .object([
            "series": .array([.number(1), .number(2), .number(3)]),
            "label": .string("продажи"),
        ]))
    }

    func testSameTextDifferentPayloadsAreIndependent() throws {
        let first = try decode(chatMessage(
            id: "msg-1",
            messageV1: canonical(messageID: "msg-1",
                                 blocks: "[\(textBlock(messageID: "msg-1", content: "Одинаково", render: "[\(docRender)]"))]")))
        let second = try decode(chatMessage(
            id: "msg-2",
            messageV1: canonical(messageID: "msg-2",
                                 blocks: "[\(textBlock(messageID: "msg-2", content: "Одинаково", render: "[\(widgetRender)]"))]")))

        let firstRow = try row(try XCTUnwrap(first.v1Payload).rows(conversationID: "chat-1", messageID: "msg-1"))
        let secondRow = try row(try XCTUnwrap(second.v1Payload).rows(conversationID: "chat-1", messageID: "msg-2"),
                                block: "msg-2:text:0")
        guard case let .text(firstText, firstBlocks, _) = firstRow.payload,
              case let .text(secondText, secondBlocks, _) = secondRow.payload else {
            return XCTFail("оба блока текстовые")
        }
        XCTAssertEqual(firstText, "Одинаково")
        XCTAssertEqual(secondText, "Одинаково")
        XCTAssertEqual(firstBlocks, [.doc(emptyDoc, chars: 7)])
        XCTAssertEqual(secondBlocks, [.widget("{\"title\":\"Активность\"}")])
        XCTAssertNotEqual(firstRow.id, secondRow.id)
        XCTAssertNotEqual(firstBlocks, secondBlocks)
    }
}
