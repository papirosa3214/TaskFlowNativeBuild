import XCTest
@testable import NewChatCore

/// Готовая серверная разметка текста в блоке v1 (`text_blocks`).
///
/// Решение владельца 19.11.2026 (правило «тонкий клиент без нагрева»): разметку
/// готовит сервер, телефон только рисует. Контракт ядра — не потерять её по
/// дороге: она приходит в `block.delta` (не чаще раза в 300 мс), в снимках
/// `block.start` / `block.complete` / `message.complete` и в черновике
/// сообщения (`jsonData`).
final class MessageBlockTextBlocksV1Tests: XCTestCase {
    private let markup = #"""
    [{"type": "doc", "chars": 5, "doc": {"type": "doc", "content": [
        {"type": "paragraph", "content": [{"type": "text", "text": "Привет"}]}
    ]}}]
    """#

    private func textJSON(_ extra: String = "") -> String {
        """
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "streaming",
         "format": "markdown", "content": "Привет"\(extra)}
        """
    }

    // MARK: - Разбор блока

    func testTextBlocksAreDecodedFromBlock() throws {
        let block = try XCTUnwrap(MessageBlockV1(json: try JSONValue.parse(textJSON(#", "text_blocks": \#(markup)"#))))
        guard case let .array(items)? = block.textBlocks else {
            return XCTFail("разметка сервера должна сохраниться в блоке")
        }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.objectValue?["type"]?.stringValue, "doc")
        // Текст блока остаётся авторитетным markdown, второй формы нет.
        XCTAssertEqual(block.kind, .text(format: "markdown", content: "Привет"))
    }

    func testBlockWithoutTextBlocksStaysAllowed() throws {
        let block = try XCTUnwrap(MessageBlockV1(json: try JSONValue.parse(textJSON())))
        XCTAssertNil(block.textBlocks)
    }

    // MARK: - Дельта

    func testDeltaCarriesServerMarkupAndReducerKeepsIt() throws {
        var state = MessageStateV1(conversationID: "conv-1", messageID: "msg-1")
        let origin = MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil)
        func message(_ revision: Int, _ eventSeq: Int, blocks: [MessageBlockV1] = []) -> ChatMessageV1 {
            ChatMessageV1(
                conversationID: "conv-1",
                messageID: "msg-1",
                revision: revision,
                eventSeq: eventSeq,
                role: .assistant,
                status: .streaming,
                origin: origin,
                blocks: blocks
            )
        }
        func event(_ seq: Int, _ type: MessageEventTypeV1, _ payload: MessageEventPayloadV1) -> MessageEventV1 {
            MessageEventV1(
                eventID: "evt-\(seq)",
                conversationID: "conv-1",
                messageID: "msg-1",
                seq: seq,
                messageRevision: seq,
                type: type,
                payload: payload
            )
        }

        _ = MessageReducerV1.reduce(
            &state,
            event: event(1, .messageStart, .messageStart(message(1, 1)))
        )
        _ = MessageReducerV1.reduce(
            &state,
            event: event(2, .blockStart, .blockStart(
                MessageBlockV1(blockID: "b-1", revision: 1, status: .streaming, text: "")
            ))
        )
        let delta = try XCTUnwrap(
            MessageBlockDeltaV1(json: try JSONValue.parse("""
            {"block_id": "b-1", "revision": 2, "append_text": "Привет",
             "text_blocks": \(markup)}
            """))
        )
        _ = MessageReducerV1.reduce(&state, event: event(3, .blockDelta, .blockDelta(delta)))

        let block = try XCTUnwrap(state.message?.blocks.first)
        XCTAssertEqual(block.content, "Привет")
        XCTAssertEqual(block.textBlocks, delta.textBlocks)

        // В черновике (jsonData) разметка сохраняется: после перезапуска лента
        // собирается тем же декодером.
        let body = try XCTUnwrap(state.message?.jsonData)
        let decoded = try XCTUnwrap(ChatMessageV1(json: try JSONValue.parse(body)))
        XCTAssertEqual(decoded.blocks.first?.textBlocks, delta.textBlocks)
    }

    func testDeltaWithoutMarkupKeepsTextOnly() throws {
        let delta = try XCTUnwrap(
            MessageBlockDeltaV1(json: try JSONValue.parse("""
            {"block_id": "b-1", "revision": 2, "append_text": "хвост"}
            """))
        )
        XCTAssertEqual(delta.appendText, "хвост")
        XCTAssertNil(delta.textBlocks)
    }

    func testMessageJSONKeepsTextBlocks() throws {
        let block = try XCTUnwrap(MessageBlockV1(json: try JSONValue.parse(textJSON(#", "text_blocks": \#(markup)"#))))
        let message = ChatMessageV1(
            conversationID: "conv-1",
            messageID: "msg-1",
            revision: 4,
            eventSeq: 4,
            role: .assistant,
            status: .streaming,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [block]
        )
        let decoded = try XCTUnwrap(ChatMessageV1(json: try JSONValue.parse(message.jsonData)))
        XCTAssertEqual(decoded.blocks.first?.textBlocks, block.textBlocks)
    }
}
