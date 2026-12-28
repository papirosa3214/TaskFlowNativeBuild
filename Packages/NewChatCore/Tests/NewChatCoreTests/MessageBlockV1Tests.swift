import XCTest
@testable import NewChatCore

/// Контракт блока сообщения v1: `ARCHITECTURE-v1.md` §3 — «Ключи на проводе».
/// Проверяется по одному виду на тест: известный тип разбирается в свои поля,
/// `data` — только у незнакомого, один блок несёт ровно одну нагрузку.
final class MessageBlockV1Tests: XCTestCase {
    private func block(_ json: String) throws -> MessageBlockV1? {
        MessageBlockV1(json: try JSONValue.parse(json))
    }

    private func parsed(_ json: String, file: StaticString = #filePath, line: UInt = #line) throws -> MessageBlockV1 {
        let decoded = try block(json)
        return try XCTUnwrap(decoded, "блок должен разбираться", file: file, line: line)
    }

    // MARK: - text

    func testTextKeepsMarkdownContent() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "markdown", "content": "**жирный**"}
        """#)
        XCTAssertEqual(block.kind, .text(format: "markdown", content: "**жирный**"))
        XCTAssertEqual(block.content, "**жирный**")
        XCTAssertEqual(block.format, "markdown")
        XCTAssertNil(block.data)
    }

    func testEmptyTextIsStillText() throws {
        // Пустая строка — законное содержимое: решение «пустой текст не даёт
        // видимого пузыря» принимается на экране, а не подменой вида блока.
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "streaming",
         "format": "markdown", "content": ""}
        """#)
        XCTAssertEqual(block.kind, .text(format: "markdown", content: ""))
        XCTAssertEqual(block.content, "")
    }

    func testTextWithoutContentOrWithForeignFormatIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "markdown"}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "complete",
         "format": "html", "content": "x"}
        """#))
    }

    // MARK: - table

    func testTableKeepsHeaderAlignAndRows() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "table", "revision": 2, "status": "complete",
         "header": ["поле", "значение"], "align": ["left", "right"],
         "rows": [["a", "1"], ["b", "2"]]}
        """#)
        XCTAssertEqual(block.kind, .table(MessageTableV1(
            header: ["поле", "значение"],
            align: ["left", "right"],
            rows: [["a", "1"], ["b", "2"]]
        )))
        // Текста у таблицы нет — и это пустая строка, а не «нет содержимого».
        XCTAssertEqual(block.content, "")
        XCTAssertNil(block.format)
        XCTAssertNil(block.data)
    }

    func testTableWithoutHeaderOrRowsIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "table", "revision": 1, "status": "complete",
         "rows": [["a"]]}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "table", "revision": 1, "status": "complete",
         "header": ["a"]}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "table", "revision": 1, "status": "complete",
         "header": [], "rows": []}
        """#))
    }

    // MARK: - widget

    func testWidgetKeepsComponentAndProps() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "checklist", "props": {"items": [{"text": "a", "done": true}]}}
        """#)
        guard case let .widget(widget) = block.kind else {
            return XCTFail("ожидался виджет, получено \(block.kind)")
        }
        XCTAssertEqual(widget.component, "checklist")
        XCTAssertEqual(widget.props, try JSONValue.parse(#"{"items": [{"text": "a", "done": true}]}"#))
        XCTAssertNil(block.data)
    }

    func testWidgetWithoutPropsOrWithNonObjectPropsIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "checklist"}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "checklist", "props": [1, 2]}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "  ", "props": {}}
        """#))
    }

    func testWidgetIndexSurvivesRoundTrip() throws {
        // Сервер кладёт 0-based номер ограды ```widget и в живой блок, и в
        // `blocks_v1` (`ARCHITECTURE-v1.md` §3). Номер обязан пережить
        // decode → запись черновика → decode: иначе после перезапуска отметка
        // чек-листа уйдёт чужому виджету.
        let decoded = try parsed(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "checklist", "props": {"items": []}, "widget_index": 7}
        """#)
        guard case let .widget(widget) = decoded.kind else {
            return XCTFail("ожидался виджет, получено \(decoded.kind)")
        }
        XCTAssertEqual(widget.widgetIndex, 7)
        XCTAssertEqual(decoded.jsonValue.objectValue?["widget_index"], .number(7))

        let stored = try parsed(try XCTUnwrap(decoded.jsonValue.jsonText))
        XCTAssertEqual(stored.jsonValue.objectValue?["widget_index"], .number(7))
        guard case let .widget(storedWidget) = stored.kind else {
            return XCTFail("ожидался виджет после записи, получено \(stored.kind)")
        }
        XCTAssertEqual(storedWidget.widgetIndex, 7)
        XCTAssertEqual(storedWidget, widget)

        // Присутствующее значение, которое не является целым ≥ 0, — невалидный
        // блок, а не «номера нет».
        for broken in ["null", "\"7\"", "7.5", "-1", "true"] {
            XCTAssertNil(try block(#"""
            {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
             "component": "checklist", "props": {}, "widget_index": \#(broken)}
            """#), "widget_index: \(broken) должен отклоняться")
        }

        // Отсутствие ключа допускается: старые тела не перестают читаться.
        let withoutIndex = try parsed(#"""
        {"block_id": "b-2", "type": "widget", "revision": 1, "status": "complete",
         "component": "checklist", "props": {}}
        """#)
        guard case let .widget(noIndexWidget) = withoutIndex.kind else {
            return XCTFail("ожидался виджет, получено \(withoutIndex.kind)")
        }
        XCTAssertNil(noIndexWidget.widgetIndex)
        XCTAssertNil(withoutIndex.jsonValue.objectValue?["widget_index"])
    }

    // MARK: - interactive

    func testInteractiveKeepsAllowedActionsAndCaption() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "interactive", "revision": 1, "status": "complete",
         "allowed_actions": ["approve", "reject"], "caption": "Подтвердить?"}
        """#)
        guard case let .interactive(interactive) = block.kind else {
            return XCTFail("ожидался интерактивный блок, получено \(block.kind)")
        }
        XCTAssertEqual(interactive.allowedActions, .array([.string("approve"), .string("reject")]))
        XCTAssertEqual(interactive.caption, "Подтвердить?")
    }

    func testInteractiveWithoutActionsIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "interactive", "revision": 1, "status": "complete",
         "caption": "Подтвердить?"}
        """#))
    }

    // MARK: - attachment

    func testAttachmentKeepsKindURLAndOptionalFields() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "attachment", "revision": 1, "status": "complete",
         "kind": "image", "url": "https://x/y.png", "mime": "image/png",
         "size": 1024, "caption": "кадр"}
        """#)
        XCTAssertEqual(block.kind, .attachment(MessageAttachmentV1(
            kind: "image", url: "https://x/y.png", mime: "image/png", size: 1024, caption: "кадр"
        )))

        let minimal = try parsed(#"""
        {"block_id": "b-2", "type": "attachment", "revision": 1, "status": "complete",
         "kind": "file", "url": "https://x/y.pdf"}
        """#)
        XCTAssertEqual(minimal.kind, .attachment(MessageAttachmentV1(kind: "file", url: "https://x/y.pdf")))
    }

    func testAttachmentWithoutURLIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "attachment", "revision": 1, "status": "complete",
         "kind": "file"}
        """#))
    }

    // MARK: - step

    func testStepKeepsTitleStateAndDetail() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "step", "revision": 1, "status": "complete",
         "title": "Сборка", "state": "running", "detail": "2 из 3"}
        """#)
        XCTAssertEqual(block.kind, .step(MessageStepV1(title: "Сборка", state: "running", detail: "2 из 3")))

        let minimal = try parsed(#"""
        {"block_id": "b-2", "type": "step", "revision": 1, "status": "complete",
         "title": "Сборка", "state": "done"}
        """#)
        XCTAssertEqual(minimal.kind, .step(MessageStepV1(title: "Сборка", state: "done")))
    }

    func testStepCarriesOutputWhenPresent() throws {
        // Ответ инструмента приходит только у завершённого шага (MAK-160).
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "step", "revision": 1, "status": "complete",
         "title": "bash", "state": "done", "detail": "./deploy.sh",
         "output": "готово: артефакт 4f3c1d9a8b7e6f5d4c3b2a19"}
        """#)
        guard case let .step(step) = block.kind else { return XCTFail("не шаг") }
        XCTAssertEqual(step.output, "готово: артефакт 4f3c1d9a8b7e6f5d4c3b2a19")

        // У идущего шага поля нет — шаг остаётся в ленте.
        let running = try parsed(#"""
        {"block_id": "b-2", "type": "step", "revision": 1, "status": "streaming",
         "title": "bash", "state": "running"}
        """#)
        guard case let .step(runningStep) = running.kind else { return XCTFail("не шаг") }
        XCTAssertNil(runningStep.output)
    }

    func testT3DelegationLinkRemainsStructuredThroughRoundTrip() throws {
        let linked = try parsed(#"""
        {"block_id":"t3","type":"step","revision":2,"status":"complete",
         "title":"taskflow_t3_delegate","state":"done","output":"bounded output",
         "t3_link":{"hostId":"machine-a","threadId":"literal%2F","runId":"r",
                    "providerInstanceId":"pi","model":"local","status":"completed","delegationId":"d"}}
        """#)
        guard case let .step(step) = linked.kind else { return XCTFail("not step") }
        XCTAssertEqual(step.t3Link?.hostId, "machine-a")
        XCTAssertEqual(step.t3Link?.threadId, "literal%2F")
        let restored = try XCTUnwrap(MessageBlockV1(json: linked.jsonValue))
        guard case let .step(reloaded) = restored.kind else { return XCTFail("not step") }
        XCTAssertEqual(reloaded.t3Link, step.t3Link)
        let untrusted = try parsed(#"""
        {"block_id":"plain","type":"step","revision":1,"status":"complete",
         "title":"bash","state":"done","output":"{\"hostId\":\"fake\",\"threadId\":\"fake\"}"}
        """#)
        guard case let .step(plain) = untrusted.kind else { return XCTFail("not step") }
        XCTAssertNil(plain.t3Link)
        let malformed = try parsed(#"""
        {"block_id":"bad","type":"step","revision":1,"status":"complete",
         "title":"taskflow_t3_delegate","state":"done","t3_link":{"hostId":"a","threadId":""}}
        """#)
        guard case let .step(bad) = malformed.kind else { return XCTFail("not step") }
        XCTAssertNil(bad.t3Link)
    }

    func testStepWithoutStateIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "step", "revision": 1, "status": "complete",
         "title": "Сборка"}
        """#))
    }

    // MARK: - thinking

    func testThinkingKeepsContentAndCollapsed() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "thinking", "revision": 1, "status": "complete",
         "content": "думаю", "collapsed": true}
        """#)
        XCTAssertEqual(block.kind, .thinking(MessageThinkingV1(content: "думаю", collapsed: true)))
        // Текст размышления — единственный текст этого блока.
        XCTAssertEqual(block.content, "думаю")
    }

    func testThinkingWithoutCollapsedIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "thinking", "revision": 1, "status": "complete",
         "content": "думаю"}
        """#))
    }

    // MARK: - незнакомый тип

    func testUnknownTypeKeepsDataAndNothingElse() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "chart_v7", "revision": 3, "status": "complete",
         "data": {"series": [1, 2.5]}}
        """#)
        XCTAssertEqual(block.kind, .unknown(try JSONValue.parse(#"{"series": [1, 2.5]}"#)))
        XCTAssertEqual(block.data, try JSONValue.parse(#"{"series": [1, 2.5]}"#))
        XCTAssertEqual(block.content, "")
        XCTAssertNil(block.format)
    }

    func testUnknownTypeWithoutDataIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "chart_v7", "revision": 1, "status": "complete"}
        """#))
    }

    // MARK: - Одна нагрузка на блок

    func testKnownTypeIgnoresDataAndTypedFieldsWin() throws {
        let block = try parsed(#"""
        {"block_id": "b-1", "type": "table", "revision": 1, "status": "complete",
         "header": ["a"], "rows": [["1"]], "data": {"старое": true}}
        """#)
        XCTAssertEqual(block.kind, .table(MessageTableV1(header: ["a"], rows: [["1"]])))
        XCTAssertNil(block.data)
    }

    func testKnownTypeDoesNotFallBackToData() throws {
        // Нет типизированных полей — блок не принимается. Подставить `data`
        // вместо них значило бы угадать содержимое.
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "step", "revision": 1, "status": "complete",
         "data": {"title": "Сборка", "state": "done"}}
        """#))
    }

    func testNonFiniteNumberInsideTypedPayloadIsRejected() throws {
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "card", "props": {"bad": 1e400}}
        """#))
    }

    // MARK: - Общая обвязка

    func testIdentityAndStatusAreRequired() throws {
        XCTAssertNil(try block(#"""
        {"type": "text", "revision": 1, "status": "complete", "format": "markdown", "content": "x"}
        """#))
        XCTAssertNil(try block(#"""
        {"block_id": "b-1", "type": "text", "revision": 1, "status": "полузакрыт",
         "format": "markdown", "content": "x"}
        """#))
    }
}
