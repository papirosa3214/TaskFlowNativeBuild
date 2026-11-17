import XCTest
import NewChatCore

/// Мост канонического сообщения v1 к существующей серверной разметке.
///
/// Проверяется настоящий адаптер: `ChatMessageV1RenderBridge.rows(for:)` на
/// настоящих `ChatMessageV1`/`MessageBlockV1` из `NewChatCore` и настоящем
/// `ChatServerBlock` приложения. Мост только данные: строки канонического
/// текста и готовые серверные блоки, без Markdown-парсера, без HTML и без
/// регистрации по тексту.
final class ChatMessageV1RenderBridgeTests: XCTestCase {
    // MARK: - Вспомогательное

    private func message(_ json: String, file: StaticString = #filePath, line: UInt = #line) throws -> ChatMessageV1 {
        let value = try NewChatCore.JSONValue.parse(json)
        return try XCTUnwrap(ChatMessageV1(json: value), "ожидалось валидное сообщение v1", file: file, line: line)
    }

    /// Сообщение с одним текстовым блоком и готовой серверной разметкой.
    private func textMessage(
        conversation: String = "conv-1",
        messageID: String = "msg-1",
        revision: Int = 1,
        blockID: String? = nil,
        status: String = "streaming",
        content: String,
        render: String
    ) -> String {
        let block = blockID ?? "\(messageID):text:0"
        return """
        {
          "schema_version": 1,
          "conversation_id": "\(conversation)",
          "message_id": "\(messageID)",
          "revision": \(revision),
          "event_seq": 1,
          "role": "assistant",
          "status": "streaming",
          "origin": {"kind": "assistant", "run_id": "run-1", "input_message_id": null},
          "blocks": [
            {
              "block_id": "\(block)",
              "type": "text",
              "revision": \(revision),
              "status": "\(status)",
              "format": "markdown",
              "content": \(escapedJSON(content)),
              "render_blocks": \(render)
            }
          ]
        }
        """
    }

    private func escapedJSON(_ text: String) -> String {
        let data = try! JSONEncoder().encode(text)
        return String(data: data, encoding: .utf8)!
    }

    private func textNode(_ text: String) -> JSONValue {
        .object(["type": .string("text"), "text": .string(text)])
    }

    /// Готовый документ сервера в модели приложения (тот же payload, что в `docRender`).
    private var emptyDoc: JSONValue {
        .object(["type": .string("doc"), "content": .array([])])
    }

    // Готовые серверные блоки в том виде, в каком их присылает сервер.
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
        try XCTUnwrap(rows.first(where: { $0.id.blockID == block }), "нет строки блока \(block)", file: file, line: line)
    }

    // MARK: - Готовая разметка

    func testPreparedDocTableWidgetKeepsServerOrderAndContent() throws {
        let json = textMessage(content: "Готово.", render: "[\(docRender),\(tableRender),\(widgetRender)]")
        let rows = ChatMessageV1RenderBridge.rows(for: try message(json))

        XCTAssertEqual(rows.count, 1)
        let one = try row(rows)
        XCTAssertEqual(one.id, .init(conversationID: "conv-1", messageID: "msg-1", blockID: "msg-1:text:0"))
        XCTAssertEqual(one.blockType, "text")
        XCTAssertEqual(one.format, "markdown")
        XCTAssertEqual(one.status, .streaming)
        XCTAssertEqual(one.revision, 1)

        guard case let .text(content, blocks, isStreaming) = one.payload else {
            return XCTFail("текстовый блок должен дать текстовую строку, а не заглушку")
        }
        XCTAssertEqual(content, "Готово.")
        XCTAssertTrue(isStreaming)
        XCTAssertEqual(blocks, [
            .doc(emptyDoc, chars: 7),
            .table(header: [.array([textNode("H")])],
                   align: ["leading"],
                   rows: [[.array([textNode("C")])]],
                   chars: 2),
            .widget("{\"title\":\"Активность\"}"),
        ])
    }

    func testUnknownRenderElementStaysUnknownAndNeverBecomesHTML() throws {
        let render = "{\"type\":\"future_render\",\"payload\":{\"value\":42}}"
        let rows = ChatMessageV1RenderBridge.rows(for: try message(textMessage(content: "Текст", render: "[\(render)]")))

        guard case let .text(content, blocks, _) = try row(rows).payload else {
            return XCTFail("текстовая строка должна остаться текстовой")
        }
        XCTAssertEqual(content, "Текст")
        XCTAssertEqual(blocks, [.unknown])
        for block in blocks {
            if case .html = block { XCTFail("неизвестный тип не должен становиться HTML") }
        }
    }

    // MARK: - Одинаковый текст, разная разметка

    func testSameTextDifferentRenderPayloadsAreNotMixed() throws {
        let first = ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(conversation: "conv-1", messageID: "msg-1", content: "Одинаково",
                        render: "[\(docRender)]")))
        let second = ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(conversation: "conv-1", messageID: "msg-2", content: "Одинаково",
                        render: "[\(widgetRender)]")))

        let firstRow = try row(first, block: "msg-1:text:0")
        let secondRow = try row(second, block: "msg-2:text:0")
        guard case let .text(firstText, firstBlocks, _) = firstRow.payload,
              case let .text(secondText, secondBlocks, _) = secondRow.payload else {
            return XCTFail("оба блока текстовые")
        }
        XCTAssertEqual(firstText, "Одинаково")
        XCTAssertEqual(secondText, "Одинаково")
        XCTAssertEqual(firstBlocks, [.doc(emptyDoc, chars: 7)])
        XCTAssertEqual(secondBlocks, [.widget("{\"title\":\"Активность\"}")])
        XCTAssertNotEqual(firstBlocks, secondBlocks, "разные payload не должны сливаться по тексту")
    }

    // MARK: - Идентичность

    func testIdentityIgnoresRevisionAndContent() throws {
        let early = ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(revision: 2, content: "начало", render: "[]")))
        let late = ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(revision: 9, status: "complete", content: "начало и продолжение", render: "[\(docRender)]")))

        let earlyRow = try row(early)
        let lateRow = try row(late)
        XCTAssertEqual(earlyRow.id, lateRow.id)
        XCTAssertEqual(lateRow.revision, 9)
        guard case let .text(lateText, _, isStreaming) = lateRow.payload else { return XCTFail("текст") }
        XCTAssertEqual(lateText, "начало и продолжение")
        XCTAssertFalse(isStreaming)
    }

    func testIdentityDiffersByConversationMessageAndBlock() throws {
        let base = try row(ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(content: "x", render: "[]"))))
        let otherConversation = try row(ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(conversation: "conv-2", content: "x", render: "[]"))))
        let otherMessage = try row(ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(messageID: "msg-2", content: "x", render: "[]"))), block: "msg-2:text:0")
        let otherBlock = try row(ChatMessageV1RenderBridge.rows(for: try message(
            textMessage(blockID: "msg-1:text:9", content: "x", render: "[]"))), block: "msg-1:text:9")

        XCTAssertNotEqual(base.id, otherConversation.id)
        XCTAssertNotEqual(base.id, otherMessage.id)
        XCTAssertNotEqual(base.id, otherBlock.id)
    }

    // MARK: - Неизвестный канонический блок

    func testUnknownCanonicalBlockRetainsDataWithoutHTMLFallback() throws {
        let json = """
        {
          "schema_version": 1,
          "conversation_id": "conv-1",
          "message_id": "msg-1",
          "revision": 4,
          "event_seq": 1,
          "role": "assistant",
          "status": "complete",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "msg-1:chart_v7:0", "type": "chart_v7", "revision": 4,
             "status": "complete", "data": {"series": [1, 2, 3], "label": "продажи"}}
          ]
        }
        """
        let rows = ChatMessageV1RenderBridge.rows(for: try message(json))

        XCTAssertEqual(rows.count, 1)
        let one = try row(rows, block: "msg-1:chart_v7:0")
        XCTAssertEqual(one.blockType, "chart_v7")
        XCTAssertNil(one.format)
        XCTAssertEqual(one.revision, 4)
        guard case let .unsupported(type, data) = one.payload else {
            return XCTFail("неизвестный канонический тип — заглушка, не разметка")
        }
        XCTAssertEqual(type, "chart_v7")
        XCTAssertEqual(data, .object([
            "series": .array([.number(1), .number(2), .number(3)]),
            "label": .string("продажи"),
        ]))
    }

    // MARK: - Немая разметка и битые элементы

    func testEmptyRenderKeepsCanonicalContent() throws {
        let rows = ChatMessageV1RenderBridge.rows(for: try message(textMessage(content: "Живой текст", render: "[]")))

        guard case let .text(content, blocks, isStreaming) = try row(rows).payload else {
            return XCTFail("пустая разметка не отменяет текст")
        }
        XCTAssertEqual(content, "Живой текст")
        XCTAssertEqual(blocks, [])
        XCTAssertTrue(isStreaming)
    }

    func testMissingRenderBlocksKeepsCanonicalContent() throws {
        let json = """
        {
          "schema_version": 1,
          "conversation_id": "conv-1",
          "message_id": "msg-1",
          "revision": 3,
          "event_seq": 1,
          "role": "assistant",
          "status": "streaming",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "msg-1:text:0", "type": "text", "revision": 3, "status": "streaming",
             "format": "markdown", "content": "Пока без разметки", "render_blocks": []}
          ]
        }
        """
        guard case let .text(content, blocks, _) = try row(ChatMessageV1RenderBridge.rows(for: try message(json))).payload
        else { return XCTFail("текст") }
        XCTAssertEqual(content, "Пока без разметки")
        XCTAssertEqual(blocks, [])
    }

    func testMalformedPreparedElementDoesNotDropContentSilently() throws {
        // `doc` без самого документа: существующий `ChatServerBlock` такой
        // элемент не разбирает. Мост не должен терять строку молча.
        let broken = "{\"type\":\"doc\"}"
        let json = textMessage(content: "Текст с битой разметкой", render: "[\(broken)]")
        let rows = ChatMessageV1RenderBridge.rows(for: try message(json))

        XCTAssertEqual(rows.count, 1)
        let one = try row(rows)
        guard case let .unsupported(type, data) = one.payload else {
            return XCTFail("битый подготовленный элемент — безопасная заглушка, а не тихий пропуск")
        }
        XCTAssertEqual(type, "text")
        // Исходные данные сохранены целиком, а не выброшены.
        guard case let .array(values)? = data, values.count == 1,
              case let .object(element) = values[0] else {
            return XCTFail("ожидался исходный массив render_blocks")
        }
        XCTAssertEqual(element["type"], .string("doc"))
    }

    // MARK: - Метаданные и точность источника

    func testMetadataAndSourceAreExact() throws {
        let content = "Строка 1\nСтрока 2\t\\\\ и кавычки \"тут\" — юникод"
        let json = textMessage(revision: 7, blockID: "msg-1:text:5", status: "complete",
                               content: content, render: "[\(docRender)]")
        let rows = ChatMessageV1RenderBridge.rows(for: try message(json))

        let one = try row(rows, block: "msg-1:text:5")
        XCTAssertEqual(one.blockType, "text")
        XCTAssertEqual(one.format, "markdown")
        XCTAssertEqual(one.status, .complete)
        XCTAssertEqual(one.revision, 7)
        guard case let .text(source, _, isStreaming) = one.payload else { return XCTFail("текст") }
        XCTAssertEqual(source, content, "канонический текст переносится без правок")
        XCTAssertFalse(isStreaming)
    }

    // MARK: - Граница блока и порядок

    func testRowsKeepBlockBoundaryAndOrder() throws {
        let json = """
        {
          "schema_version": 1,
          "conversation_id": "conv-1",
          "message_id": "msg-1",
          "revision": 2,
          "event_seq": 1,
          "role": "assistant",
          "status": "streaming",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "msg-1:text:0", "type": "text", "revision": 2, "status": "streaming",
             "format": "markdown", "content": "Первый", "render_blocks": []},
            {"block_id": "msg-1:chart_v7:1", "type": "chart_v7", "revision": 1, "status": "complete",
             "data": {"v": 1}},
            {"block_id": "msg-1:text:2", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "Второй", "render_blocks": []}
          ]
        }
        """
        let rows = ChatMessageV1RenderBridge.rows(for: try message(json))

        XCTAssertEqual(rows.map(\.id.blockID), ["msg-1:text:0", "msg-1:chart_v7:1", "msg-1:text:2"])
        guard case let .text(first, _, _) = rows[0].payload,
              case .unsupported = rows[1].payload,
              case let .text(second, _, _) = rows[2].payload else {
            return XCTFail("границы блоков и порядок должны сохраниться")
        }
        XCTAssertEqual(first, "Первый")
        XCTAssertEqual(second, "Второй", "текст блоков не склеивается")
    }

    func testDeepUnknownRenderPayloadRemainsDataWithoutCrashing() {
        var nested = NewChatCore.JSONValue.string("leaf")
        for _ in 0..<1500 { nested = .array([nested]) }
        let render = NewChatCore.JSONValue.object([
            "type": .string("future_render"), "data": nested
        ])
        let block = MessageBlockV1(blockID: "deep", type: "text", revision: 1,
                                   status: .complete, format: "markdown", content: "Kept text",
                                   renderBlocks: [render])
        let snapshot = ChatMessageV1(conversationID: "deep-chat", messageID: "deep-message",
                                     revision: 1, eventSeq: 0, role: .assistant, status: .complete,
                                     origin: .init(kind: .legacy, runID: nil, inputMessageID: nil), blocks: [block])
        let rows = ChatMessageV1RenderBridge.rows(for: snapshot)
        XCTAssertEqual(rows.count, 1)
        switch rows.first?.payload {
        case let .text(content, blocks, _):
            XCTAssertEqual(content, "Kept text")
            XCTAssertEqual(blocks, [.unknown])
        case .unsupported(_, let data):
            // Existing legacy decoder may reject excessive JSON depth. Keep the original payload.
            XCTAssertNotNil(data)
        case nil:
            XCTFail("deep payload must not discard its canonical row")
        }
    }
}
