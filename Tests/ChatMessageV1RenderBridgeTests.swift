import XCTest
import NewChatCore

/// Мост канонического сообщения v1 к экрану: один блок — одна строка.
///
/// Текст на проводе существует в одном виде — Markdown. Готовой раскладки
/// (`render_blocks`) в блоке больше нет: снятый ключ принимается и
/// отбрасывается, второй путь отрисовки не появляется.
final class ChatMessageV1RenderBridgeTests: XCTestCase {
    // MARK: - Текст

    func testTextBlockCarriesMarkdownOnly() throws {
        let message = try Self.message(blocks: [Self.textBlock(json: #"""
        {"block_id": "b-1", "type": "text", "revision": 3, "status": "streaming",
         "format": "markdown", "content": "## Заголовок\n\n**жирный** и `код`"}
        """#)])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.id, .init(conversationID: "conv", messageID: "msg", blockID: "b-1"))
        XCTAssertEqual(row.blockType, "text")
        XCTAssertEqual(row.format, "markdown")
        XCTAssertEqual(row.status, .streaming)
        XCTAssertEqual(row.revision, 3)
        // Ровно одно поле с текстом: готовой раскладки в строке нет.
        XCTAssertEqual(row.payload, .text(content: "## Заголовок\n\n**жирный** и `код`", isStreaming: true))
    }

    func testEmptyStreamingTextStaysOneTextRow() throws {
        let message = try Self.message(blocks: [Self.textBlock(json: #"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "streaming",
         "format": "markdown", "content": ""}
        """#)])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.payload, .text(content: "", isStreaming: true))
    }

    // MARK: - Снятая разметка

    func testRemovedRenderBlocksAreAcceptedAndIgnored() throws {
        let withRender = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "markdown", "content": "Текст",
         "render_blocks": [
           {"type": "doc", "doc": {"type": "doc", "content": [{"type": "paragraph"}]}, "chars": 5},
           {"type": "table", "doc": {"type": "table"}, "chars": 5},
           {"type": "widget", "doc": {"type": "chart"}, "chars": 5}
         ]}
        """#])
        let withoutRender = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "markdown", "content": "Текст"}
        """#])

        let first = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: withRender).first)
        let second = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: withoutRender).first)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.payload, .text(content: "Текст", isStreaming: false))
    }

    func testMalformedRemovedRenderValueDoesNotDropText() throws {
        // Ключа больше нет в контракте: даже мусор в нём не делает блок
        // недопустимым и не превращает текст в заглушку.
        let message = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "markdown", "content": "Текст", "render_blocks": {"broken": [1, null]}}
        """#])
        let row = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: message).first)
        XCTAssertEqual(row.payload, .text(content: "Текст", isStreaming: false))
    }

    // MARK: - Тождество строки

    func testIdentityIgnoresRevisionAndContent() throws {
        let first = try Self.minimalTextMessage(revision: 1, blockRevision: 1, content: "старый")
        let second = try Self.minimalTextMessage(revision: 9, blockRevision: 7, content: "новый")

        let firstRows = ChatMessageV1RenderBridge.rows(for: first)
        let secondRows = ChatMessageV1RenderBridge.rows(for: second)
        XCTAssertEqual(firstRows.map(\.id), secondRows.map(\.id))
        XCTAssertNotEqual(firstRows.first?.revision, secondRows.first?.revision)
        XCTAssertNotEqual(firstRows.first?.payload, secondRows.first?.payload)
    }

    func testIdentityDiffersByConversationMessageAndBlock() throws {
        let base = try Self.textRow(conversation: "c", message: "m", block: "b")
        XCTAssertNotEqual(base.id, try Self.textRow(conversation: "c2", message: "m", block: "b").id)
        XCTAssertNotEqual(base.id, try Self.textRow(conversation: "c", message: "m2", block: "b").id)
        XCTAssertNotEqual(base.id, try Self.textRow(conversation: "c", message: "m", block: "b2").id)
    }

    // MARK: - Незнакомый блок

    func testUnknownCanonicalBlockRetainsDataWithoutHTMLFallback() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "u-1", "type": "future-chart", "revision": 2, "status": "complete",
         "data": {"series": [1, 2, 3], "meta": {"keep": true}, "html": "<b>x</b>"}}
        """#])

        let row = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: message).first)
        XCTAssertEqual(row.blockType, "future-chart")
        XCTAssertNil(row.format)
        guard case let .unsupported(type, data) = row.payload else {
            return XCTFail("незнакомый блок обязан остаться данными")
        }
        XCTAssertEqual(type, "future-chart")
        XCTAssertEqual(data?["series"]?.arrayValue?.count, 3)
        XCTAssertEqual(data?["meta"]?["keep"]?.boolValue, true)
        XCTAssertEqual(data?["html"]?.stringValue, "<b>x</b>")
    }

    func testDeepUnknownPayloadRemainsDataWithoutCrashing() throws {
        var payload = #"{"leaf": true}"#
        for _ in 0..<1500 { payload = "{\"n\":\(payload)}" }
        let block = """
        {"block_id": "deep", "type": "future-deep", "revision": 1, "status": "complete", "data": \(payload)}
        """
        let message = try Self.message(blocks: [block])

        let row = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: message).first)
        guard case let .unsupported(_, data) = row.payload else {
            return XCTFail("глубокий блок обязан остаться данными")
        }
        XCTAssertNotNil(data)
    }

    // MARK: - Границы и порядок блоков

    func testRowsKeepBlockBoundaryAndOrder() throws {
        let message = try Self.message(blocks: [
            Self.textBlock(json: #"""
            {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "первый"}
            """#),
            #"{"block_id": "b-2", "type": "future", "revision": 1, "status": "complete", "data": {}}"#,
            Self.textBlock(json: #"""
            {"block_id": "b-3", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "второй"}
            """#),
        ])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        XCTAssertEqual(rows.map(\.id.blockID), ["b-1", "b-2", "b-3"])
        XCTAssertEqual(rows.map(\.blockType), ["text", "future", "text"])
        // Текст блоков не склеивается и не редактируется мостом.
        XCTAssertEqual(rows[0].payload, .text(content: "первый", isStreaming: false))
        XCTAssertEqual(rows[2].payload, .text(content: "второй", isStreaming: false))
    }

    // MARK: - Фикстуры

    private static func textRow(conversation: String, message: String, block: String) throws -> ChatMessageV1RenderRow {
        let json = """
        {"schema_version": 1, "conversation_id": "\(conversation)", "message_id": "\(message)",
         "revision": 1, "event_seq": 0, "role": "assistant", "status": "complete",
         "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
         "blocks": [
           {"block_id": "\(block)", "type": "text", "revision": 1, "status": "complete",
            "format": "markdown", "content": "x"}
         ]}
        """
        let decoded = try XCTUnwrap(ChatMessageV1(json: try NewChatCore.JSONValue.parse(json)))
        return try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: decoded).first)
    }

    private static func minimalTextMessage(revision: Int, blockRevision: Int, content: String) throws -> ChatMessageV1 {
        let json = """
        {"schema_version": 1, "conversation_id": "conv", "message_id": "msg",
         "revision": \(revision), "event_seq": 0, "role": "assistant", "status": "complete",
         "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
         "blocks": [
           {"block_id": "b-1", "type": "text", "revision": \(blockRevision), "status": "complete",
            "format": "markdown", "content": "\(content)"}
         ]}
        """
        return try XCTUnwrap(ChatMessageV1(json: try NewChatCore.JSONValue.parse(json)))
    }

    private static func textBlock(json: String) -> String { json }

    private static func message(
        conversation: String = "conv",
        messageID: String = "msg",
        revision: Int = 1,
        status: String = "complete",
        blocks: [String]
    ) throws -> ChatMessageV1 {
        let json = """
        {"schema_version": 1, "conversation_id": "\(conversation)", "message_id": "\(messageID)",
         "revision": \(revision), "event_seq": 0, "role": "assistant", "status": "\(status)",
         "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
         "blocks": [\(blocks.joined(separator: ","))]}
        """
        return try XCTUnwrap(ChatMessageV1(json: try NewChatCore.JSONValue.parse(json)))
    }
}
