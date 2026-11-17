import XCTest
@testable import NewChatCore

/// Контракт первой реализации общего сообщения v1.
/// Только данные и валидация: ни SwiftUI, ни сети, ни runtime.
final class ChatMessageV1DecodingTests: XCTestCase {
    private func decode(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws -> ChatMessageV1 {
        let json = try JSONValue.parse(text)
        return try XCTUnwrap(ChatMessageV1(json: json), "ожидалось валидное сообщение", file: file, line: line)
    }

    private func decodeNil(_ text: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let json = try JSONValue.parse(text)
        XCTAssertNil(ChatMessageV1(json: json), "сообщение должно быть отвергнуто", file: file, line: line)
    }

    // MARK: - Валидная форма

    func testDecodesMixedTextAndUnknownBlocks() throws {
        let message = try decode(#"""
        {
          "schema_version": 1,
          "conversation_id": "conv-1",
          "message_id": "msg-1",
          "revision": 3,
          "event_seq": 42,
          "role": "assistant",
          "status": "streaming",
          "origin": {"kind": "assistant", "run_id": "run-9", "input_message_id": "input-3"},
          "blocks": [
            {
              "block_id": "msg-1:text:0",
              "type": "text",
              "revision": 2,
              "status": "streaming",
              "format": "markdown",
              "content": "Готово.\nВторая строка.",
              "render_blocks": [{"type": "doc", "doc": {"type": "doc", "content": []}, "chars": 7}]
            },
            {
              "block_id": "msg-1:unknown:1",
              "type": "chart_v7",
              "revision": 1,
              "status": "complete",
              "data": {"series": [1, 2, 3], "label": "продажи"}
            }
          ]
        }
        """#)

        XCTAssertEqual(message.schemaVersion, 1)
        XCTAssertEqual(message.conversationID, "conv-1")
        XCTAssertEqual(message.messageID, "msg-1")
        XCTAssertEqual(message.revision, 3)
        XCTAssertEqual(message.eventSeq, 42)
        XCTAssertEqual(message.role, .assistant)
        XCTAssertEqual(message.status, .streaming)
        XCTAssertEqual(message.origin.kind, .assistant)
        XCTAssertEqual(message.origin.runID, "run-9")
        XCTAssertEqual(message.origin.inputMessageID, "input-3")
        XCTAssertEqual(message.blocks.count, 2)

        let text = message.blocks[0]
        XCTAssertEqual(text.blockID, "msg-1:text:0")
        XCTAssertEqual(text.type, "text")
        XCTAssertEqual(text.revision, 2)
        XCTAssertEqual(text.status, .streaming)
        XCTAssertEqual(text.format, "markdown")
        XCTAssertEqual(text.content, "Готово.\nВторая строка.")
        // `render_blocks` из того же блока не сохраняется: готовой раскладки
        // у клиента нет, остаётся один Markdown.

        let unknown = message.blocks[1]
        XCTAssertEqual(unknown.type, "chart_v7")
        XCTAssertNil(unknown.format)
        // Текст у незнакомого блока — пустая строка, а не отсутствие: запасного
        // пути «если текста нет, возьмём `data`» у блока нет.
        XCTAssertEqual(unknown.content, "")
        XCTAssertEqual(unknown.data?["label"]?.stringValue, "продажи")
        XCTAssertEqual(unknown.data?["series"]?.arrayValue?.count, 3)
    }

    func testNullableProvenanceAndExactIdentifiers() throws {
        let message = try decode(#"""
        {
          "schema_version": 1,
          "conversation_id": "  spaced conv  ",
          "message_id": "msg with spaces",
          "revision": 1,
          "event_seq": 0,
          "role": "user",
          "status": "complete",
          "origin": {"kind": "owner", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "", "render_blocks": []}
          ]
        }
        """#)

        XCTAssertNil(message.origin.runID)
        XCTAssertNil(message.origin.inputMessageID)
        // Непустые ID сохраняются без нормализации.
        XCTAssertEqual(message.conversationID, "  spaced conv  ")
        XCTAssertEqual(message.messageID, "msg with spaces")
        XCTAssertEqual(message.blocks[0].content, "")
        XCTAssertEqual(message.blocks[0].format, "markdown")
    }

    func testAcceptsEveryRoleAndOriginPairing() throws {
        let pairs: [(role: String, kind: String, status: String)] = [
            ("user", "owner", "complete"),
            ("assistant", "assistant", "streaming"),
            ("system", "internal", "error"),
            ("tool", "tool", "cancelled"),
            ("user", "legacy", "complete"),
            ("assistant", "legacy", "complete"),
            ("system", "legacy", "complete"),
            ("tool", "legacy", "complete"),
        ]
        for pair in pairs {
            let message = try decode(Self.message(role: pair.role, status: pair.status, originKind: pair.kind))
            XCTAssertEqual(message.role.rawValue, pair.role)
            XCTAssertEqual(message.origin.kind.rawValue, pair.kind)
            XCTAssertEqual(message.status.rawValue, pair.status)
        }
    }

    // MARK: - Отказы

    func testRejectsBadProvenance() throws {
        // Несовпадение kind и role.
        try decodeNil(Self.message(role: "assistant", originKind: "owner"))
        try decodeNil(Self.message(role: "user", originKind: "assistant"))
        try decodeNil(Self.message(role: "assistant", originKind: "internal"))
        try decodeNil(Self.message(role: "system", originKind: "tool"))
        // Пустой/пробельный ID.
        try decodeNil(Self.message(originRunID: "\"   \""))
        try decodeNil(Self.message(originInputID: "\" \\n \""))
        // Поля обязательны: отсутствие ключа не равно null.
        try decodeNil(Self.message().replacingOccurrences(of: "\"run_id\": null, ", with: ""))
        try decodeNil(Self.message().replacingOccurrences(of: ", \"input_message_id\": null", with: ""))
        // Неверные типы.
        try decodeNil(Self.message(originRunID: "17"))
        try decodeNil(Self.message(originInputID: "true"))
        try decodeNil(Self.message(originKind: "robot"))
        // Пустые ID сообщения/разговора.
        try decodeNil(Self.message(conversationID: "\"\""))
        try decodeNil(Self.message(messageID: "\"\\t\""))
    }

    func testRejectsDuplicateBlockIDs() throws {
        try decodeNil(#"""
        {
          "schema_version": 1, "conversation_id": "c", "message_id": "m",
          "revision": 1, "event_seq": 0, "role": "assistant", "status": "complete",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "same", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "a", "render_blocks": []},
            {"block_id": "same", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "b", "render_blocks": []}
          ]
        }
        """#)
    }

    func testRejectsUnsupportedSchemaVersion() throws {
        try decodeNil(Self.message(schemaVersion: "2"))
        try decodeNil(Self.message(schemaVersion: "0"))
        try decodeNil(Self.message(schemaVersion: "\"1\""))
        try decodeNil(Self.message(schemaVersion: "1.5"))
        try decodeNil(Self.message().replacingOccurrences(of: "\"schema_version\":", with: "\"schema_version_extra\":"))
    }

    func testRejectsMissingAndWrongScalarTypes() throws {
        try decodeNil(Self.message().replacingOccurrences(of: "\"conversation_id\": \"conv\"", with: "\"conversation_extra\": \"conv\""))
        try decodeNil(Self.message().replacingOccurrences(of: "\"message_id\": \"msg\"", with: "\"message_extra\": \"msg\""))
        try decodeNil(Self.message().replacingOccurrences(of: "\"role\": \"assistant\"", with: "\"role_extra\": \"assistant\""))
        try decodeNil(Self.message().replacingOccurrences(of: "\"status\": \"complete\"", with: "\"status_extra\": \"complete\""))
        try decodeNil(Self.message(blocks: "{}"))
        try decodeNil(Self.message(role: "userr"))
        try decodeNil(Self.message(role: "1"))
        try decodeNil(Self.message(status: "done"))
        try decodeNil(Self.message(status: "true"))
        try decodeNil(Self.message(conversationID: "42"))
        try decodeNil(Self.message(messageID: "null"))
        try decodeNil(Self.message(revision: "\"1\""))
        try decodeNil(Self.message(eventSeq: "false"))
        try decodeNil(Self.message(blocks: "\"blocks\""))
        try decodeNil(Self.message().replacingOccurrences(of: "\"origin\": ", with: "\"origin_extra\": ")
            .replacingOccurrences(of: "{\"kind\": \"assistant\", \"run_id\": null, \"input_message_id\": null},", with: "null,"))
    }

    func testTextBlocksRequireCanonicalShape() throws {
        // format обязан быть markdown.
        try decodeNil(Self.textBlockMessage(format: "\"html\""))
        try decodeNil(Self.textBlockMessage(format: "null"))
        try decodeNil(Self.textBlockMessage(format: nil))
        // content обязателен строкой (пустая строка допустима — проверено выше).
        try decodeNil(Self.textBlockMessage(content: "null"))
        try decodeNil(Self.textBlockMessage(content: "42"))
        try decodeNil(Self.textBlockMessage(content: nil))
        // Снятый `render_blocks` не проверяется и не валит разбор: ключа
        // больше нет в контракте, любое его значение лишнее.
        _ = try decode(Self.textBlockMessage(renderBlocks: "{}"))
        _ = try decode(Self.textBlockMessage(renderBlocks: "[1]"))
        _ = try decode(Self.textBlockMessage(renderBlocks: "[\"doc\"]"))
        _ = try decode(Self.textBlockMessage(renderBlocks: "[null]"))
        _ = try decode(Self.textBlockMessage(renderBlocks: nil))
        // Неизвестный тип требует data-объект.
        try decodeNil(Self.unknownBlockMessage(data: nil))
        try decodeNil(Self.unknownBlockMessage(data: "null"))
        try decodeNil(Self.unknownBlockMessage(data: "[]"))
        try decodeNil(Self.unknownBlockMessage(data: "\"text\""))
        // Тип и block_id непустые, статус блока ограничен.
        try decodeNil(Self.unknownBlockMessage(data: "{}").replacingOccurrences(of: "\"chart_v7\"", with: "\"\""))
        try decodeNil(Self.unknownBlockMessage(data: "{}").replacingOccurrences(of: "\"b-1\"", with: "\"  \""))
        try decodeNil(Self.unknownBlockMessage(data: "{}").replacingOccurrences(of: "\"complete\"", with: "\"done\""))
    }

    // MARK: - Сохранение payload

    func testPreservesUnknownDataAndIgnoresRemovedRenderBlocks() throws {
        let message = try decode(#"""
        {
          "schema_version": 1, "conversation_id": "c", "message_id": "m", "revision": 1,
          "event_seq": 0, "role": "assistant", "status": "complete",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": "t", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "text", "render_blocks": [
               {"type": "doc", "doc": {"type": "doc", "content": [{"type": "paragraph"}]}, "chars": 4, "extra": null}
             ]},
            {"block_id": "u", "type": "server_html_v9", "revision": 4, "status": "complete",
             "data": {"html": "<b>x</b>", "nested": {"list": [{"n": 1.5}, true, null, "s"]}, "n": -7},
             "block_extra": "игнорируется"}
          ],
          "message_extra": {"ignored": true}
        }
        """#)

        // Снятая разметка принимается, но в модель не попадает: текст
        // остаётся единственным Markdown-полем блока.
        XCTAssertEqual(message.blocks[0].content, "text")
        XCTAssertEqual(message.blocks[0].format, "markdown")

        let expectedData = try JSONValue.parse(#"""
        {"html": "<b>x</b>", "nested": {"list": [{"n": 1.5}, true, null, "s"]}, "n": -7}
        """#)
        XCTAssertEqual(message.blocks[1].data, expectedData)
        XCTAssertEqual(message.blocks[1].type, "server_html_v9")
        XCTAssertEqual(message.blocks[1].revision, 4)
    }

    func testSameTextWithDifferentIdentitiesStaysDistinct() throws {
        let first = try decode(Self.message(messageID: "\"m-1\"", blockID: "\"b-1\"", content: "\"одинаковый текст\""))
        let second = try decode(Self.message(messageID: "\"m-2\"", blockID: "\"b-2\"", content: "\"одинаковый текст\""))

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(first.blocks[0].content, second.blocks[0].content)
        XCTAssertNotEqual(first.blocks[0].blockID, second.blocks[0].blockID)
        XCTAssertEqual(first.blocks[0].format, second.blocks[0].format)
    }

    /// Текстовый блок несёт ровно Markdown и статус: лишнего поля с готовой
    /// раскладкой в модели нет, поэтому блок равен значению из своих полей.
    func testTextBlockCarriesOnlyMarkdownAndStatus() throws {
        let message = try decode(Self.textBlockMessage())
        XCTAssertEqual(message.blocks[0], MessageBlockV1(
            blockID: "b-1", revision: 1, status: .complete, text: "hi"
        ))
    }

    // MARK: - Числовые границы JS

    func testNumericGuardsMatchJSSafeIntegers() throws {
        try decodeNil(Self.message(revision: "0"))
        try decodeNil(Self.message(revision: "-1"))
        try decodeNil(Self.message(revision: "1.5"))
        try decodeNil(Self.message(revision: "1e400"))
        try decodeNil(Self.message(eventSeq: "-1"))
        try decodeNil(Self.message(eventSeq: "0.1"))
        try decodeNil(Self.message(revision: "9007199254740992"))
        try decodeNil(Self.message(eventSeq: "9007199254740992"))

        let maxMessage = try decode(Self.message(revision: "9007199254740991", eventSeq: "9007199254740991"))
        XCTAssertEqual(maxMessage.revision, 9_007_199_254_740_991)
        XCTAssertEqual(maxMessage.eventSeq, 9_007_199_254_740_991)

        try decodeNil(Self.textBlockMessage(blockRevision: "0"))
        try decodeNil(Self.textBlockMessage(blockRevision: "1.5"))
        try decodeNil(Self.textBlockMessage(blockRevision: "9007199254740992"))
        let maxBlock = try decode(Self.textBlockMessage(blockRevision: "9007199254740991"))
        XCTAssertEqual(maxBlock.blocks[0].revision, 9_007_199_254_740_991)
    }

    func testUnknownBlockIgnoresExtraKnownTypeFieldsLikeServer() throws {
        var message = try JSONValue.parse(Self.unknownBlockMessage(data: "{}")).objectValue!
        var block = message["blocks"]!.arrayValue![0].objectValue!
        block["format"] = .number(42)
        block["content"] = .null
        block["render_blocks"] = .string("extra field, ignored")
        message["blocks"] = .array([.object(block)])
        let decoded = try XCTUnwrap(ChatMessageV1(json: .object(message)))
        XCTAssertNil(decoded.blocks[0].format)
        // Текст блока читается как неопциональная строка: у незнакомого типа
        // она пустая, а не отсутствует — запасной путь «возьмём другое»
        // в модели не заводится.
        XCTAssertEqual(decoded.blocks[0].content, "")
        XCTAssertEqual(decoded.blocks[0].data, .object([:]))
    }

    /// Известные типы разбираются в свои поля, а не в `data`, — по таблице
    /// ключей `ARCHITECTURE-v1.md` §3. Разбор каждого вида проверяется
    /// подробно в `MessageBlockV1Tests`; здесь — что сообщение их принимает.
    func testKnownBlockTypesAreParsedIntoTheirOwnFields() throws {
        let blocks = #"""
        [{"block_id": "b-t", "type": "table", "revision": 1, "status": "complete",
          "header": ["поле", "значение"], "align": ["left", "right"], "rows": [["a", "1"]]},
         {"block_id": "b-s", "type": "step", "revision": 1, "status": "complete",
          "title": "Сборка", "state": "running", "detail": "2 из 3"},
         {"block_id": "b-k", "type": "thinking", "revision": 1, "status": "complete",
          "content": "думаю", "collapsed": true}]
        """#
        let message = try decode(Self.message(blocks: blocks))
        XCTAssertEqual(message.blocks.count, 3)
        XCTAssertEqual(message.blocks[0].kind, .table(MessageTableV1(
            header: ["поле", "значение"], align: ["left", "right"], rows: [["a", "1"]]
        )))
        XCTAssertEqual(message.blocks[1].kind, .step(MessageStepV1(
            title: "Сборка", state: "running", detail: "2 из 3"
        )))
        XCTAssertEqual(message.blocks[2].kind, .thinking(MessageThinkingV1(
            content: "думаю", collapsed: true
        )))
        XCTAssertNil(message.blocks[0].data)
    }

    func testRejectsNonFiniteNumbersInsideUnknownPayloadLikeServer() throws {
        try decodeNil(Self.unknownBlockMessage(data: "{\"nested\":{\"bad\":1e400}}"))
    }

    func testRemovedRenderPayloadIsNotParsedAtAll() throws {
        // Тело JSON разбирается целиком (иначе нельзя узнать границы блока),
        // но число `1e400` даёт NaN/infinity и отбрасывается без проверки
        // внутри снятого payload: на допуск блока оно не влияет.
        let message = try decode(Self.textBlockMessage(renderBlocks: "[{\"nested\":{\"bad\":1e400}}]"))
        XCTAssertEqual(message.blocks[0].content, "hi")
        XCTAssertEqual(message.blocks[0].format, "markdown")
    }

    // MARK: - Фикстуры

    private static func message(
        schemaVersion: String = "1",
        conversationID: String = "\"conv\"",
        messageID: String = "\"msg\"",
        revision: String = "1",
        eventSeq: String = "0",
        role: String = "assistant",
        status: String = "complete",
        originKind: String = "assistant",
        originRunID: String = "null",
        originInputID: String = "null",
        blocks: String = """
        [{"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
          "format": "markdown", "content": "hi"}]
        """
    ) -> String {
        """
        {
          "schema_version": \(schemaVersion),
          "conversation_id": \(conversationID),
          "message_id": \(messageID),
          "revision": \(revision),
          "event_seq": \(eventSeq),
          "role": "\(role)",
          "status": "\(status)",
          "origin": {"kind": "\(originKind)", "run_id": \(originRunID), "input_message_id": \(originInputID)},
          "blocks": \(blocks)
        }
        """
    }

    private static func message(
        messageID: String,
        blockID: String,
        content: String
    ) -> String {
        """
        {
          "schema_version": 1, "conversation_id": "conv", "message_id": \(messageID), "revision": 1,
          "event_seq": 0, "role": "assistant", "status": "complete",
          "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
          "blocks": [
            {"block_id": \(blockID), "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": \(content)}
          ]
        }
        """
    }

    private static func textBlockMessage(
        blockRevision: String = "1",
        format: String? = "\"markdown\"",
        content: String? = "\"hi\"",
        // Значение снятого ключа передаётся только затем, чтобы доказать:
        // клиент его не читает. `nil` — ключ вовсе отсутствует.
        renderBlocks: String? = nil
    ) -> String {
        var fields = [
            "\"block_id\": \"b-1\"",
            "\"type\": \"text\"",
            "\"revision\": \(blockRevision)",
            "\"status\": \"complete\"",
        ]
        if let format { fields.append("\"format\": \(format)") }
        if let content { fields.append("\"content\": \(content)") }
        if let renderBlocks { fields.append("\"render_blocks\": \(renderBlocks)") }
        return message(blocks: "[{\(fields.joined(separator: ", "))}]")
    }

    private static func unknownBlockMessage(data: String?) -> String {
        var fields = [
            "\"block_id\": \"b-1\"",
            "\"type\": \"chart_v7\"",
            "\"revision\": 1",
            "\"status\": \"complete\"",
        ]
        if let data { fields.append("\"data\": \(data)") }
        return message(blocks: "[{\(fields.joined(separator: ", "))}]")
    }
}
