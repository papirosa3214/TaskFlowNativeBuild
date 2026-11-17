import XCTest
@testable import NewChatCore

/// Тело черновика: сообщение v1 → байты → сообщение v1.
///
/// Проверяем именно то, ради чего писатель существует
/// (`MessageV1JSONValue.swift`): база отдаёт тело тому же декодеру, что и
/// провод, поэтому текст с переводами строк, таблица, виджет, HTML и незнакомый
/// блок обязаны вернуться без потерь.
final class MessageV1JSONValueTests: XCTestCase {
    /// Сообщение с трудным для JSON текстом: переводы строк, кавычки, обратная
    /// косая черта, табуляция и управляющий символ.
    private func textMessage(_ text: String) -> ChatMessageV1 {
        ChatMessageV1(
            conversationID: "chat-1",
            messageID: "m-1",
            revision: 2,
            eventSeq: 7,
            role: .assistant,
            status: .streaming,
            origin: MessageOriginV1(kind: .assistant, runID: nil, inputMessageID: nil),
            blocks: [
                MessageBlockV1(blockID: "m-1:text:0", revision: 1, status: .complete, text: text),
            ]
        )
    }

    func testRoundTripKeepsTextWithControlCharacters() throws {
        let text = "Первая строка\nвторая \"в кавычках\"\tтаб\\слэш\u{1}"
        let original = textMessage(text)
        let body = original.jsonData

        let parsed = try JSONValue.parse(body)
        let restored = try XCTUnwrap(ChatMessageV1(json: parsed))
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.blocks.first?.content, text)
    }

    func testIntegersAreWrittenAsIntegers() {
        let body = String(decoding: textMessage("x").jsonData, as: UTF8.self)
        XCTAssertTrue(body.contains("\"revision\":2"), body)
        XCTAssertTrue(body.contains("\"event_seq\":7"), body)
        XCTAssertTrue(body.contains("\"schema_version\":1"), body)
        XCTAssertFalse(body.contains(".0"))
    }

    func testRoundTripKeepsEveryBlockKind() throws {
        let blocks: [MessageBlockV1] = [
            MessageBlockV1(
                blockID: "b-table",
                type: "table",
                revision: 1,
                status: .complete,
                kind: .table(MessageTableV1(
                    header: ["Роль", "Статус"],
                    align: ["left", "right"],
                    rows: [["Секретарь", "ждёт"]]
                ))
            ),
            MessageBlockV1(
                blockID: "b-widget",
                type: "widget",
                revision: 1,
                status: .complete,
                kind: .widget(MessageWidgetV1(
                    component: "task-list",
                    props: .object(["tasks": .array([.string("a"), .string("b")]), "limit": .number(5)])
                ))
            ),
            MessageBlockV1(
                blockID: "b-html",
                type: "html",
                revision: 1,
                status: .complete,
                kind: .html(MessageHtmlV1(html: "<b>жирный</b>"))
            ),
            MessageBlockV1(
                blockID: "b-unknown",
                type: "chart",
                revision: 1,
                status: .complete,
                kind: .unknown(.object(["series": .array([.number(1), .number(2)])]))
            ),
            MessageBlockV1(
                blockID: "b-step",
                type: "step",
                revision: 1,
                status: .complete,
                kind: .step(MessageStepV1(title: "Поиск", state: "running", detail: nil))
            ),
            MessageBlockV1(
                blockID: "b-attach",
                type: "attachment",
                revision: 1,
                status: .complete,
                kind: .attachment(MessageAttachmentV1(kind: "image", url: "https://x/y.png", mime: "image/png", size: 12, caption: nil))
            ),
            MessageBlockV1(
                blockID: "b-think",
                type: "thinking",
                revision: 1,
                status: .complete,
                kind: .thinking(MessageThinkingV1(content: "думаю", collapsed: true))
            ),
        ]
        let original = ChatMessageV1(
            conversationID: "chat-1",
            messageID: "m-2",
            revision: 1,
            eventSeq: 0,
            role: .assistant,
            status: .complete,
            origin: MessageOriginV1(kind: .assistant, runID: "run-9", inputMessageID: "m-1"),
            blocks: blocks
        )

        let restored = try XCTUnwrap(ChatMessageV1(json: try JSONValue.parse(original.jsonData)))
        XCTAssertEqual(restored, original)
    }

    /// Обязательные поля провода пишутся всегда: `nil` — это `null`, а не
    /// отсутствие ключа. Иначе тело черновика не собиралось бы обратно.
    func testOriginKeepsNullsAsNullFields() throws {
        let original = textMessage("ok")
        let parsed = try JSONValue.parse(original.jsonData)
        let origin = try XCTUnwrap(parsed["origin"])
        XCTAssertTrue(origin["run_id"]?.isNull == true)
        XCTAssertTrue(origin["input_message_id"]?.isNull == true)
        XCTAssertEqual(origin["kind"]?.stringValue, "assistant")
    }

    /// Черновик — живой ответ: `partial` в теле не пишется, потому что у живого
    /// сообщения его быть не может, а декодер сохранённой строки ставит флаг
    /// только по полю строки.
    func testPartialIsNotWritten() throws {
        let parsed = try JSONValue.parse(textMessage("x").jsonData)
        XCTAssertNil(parsed["partial"])
        let restored = try XCTUnwrap(ChatMessageV1(json: parsed))
        XCTAssertFalse(restored.partial)
    }
}
