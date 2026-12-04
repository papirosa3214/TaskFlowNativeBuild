import XCTest
import NewChatCore
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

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

    // MARK: - Виджет

    func testWidgetBlockBecomesRowForExistingWidgetView() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "widget", "revision": 2, "status": "complete",
         "component": "card",
         "props": {"type": "card", "title": "Погода",
                   "items": [{"title": "Утро", "value": "12°"}]}}
        """#])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        // Виджет из v1 не пропадает: строка есть и она виджетная.
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.id, .init(conversationID: "conv", messageID: "msg", blockID: "b-1"))
        XCTAssertEqual(row.blockType, "widget")
        XCTAssertNil(row.format)
        XCTAssertEqual(row.revision, 2)

        // `props` доходят до вида без потерь: тот же JSON-объект, что прислал
        // сервер (порядок ключей не важен), и он же — вход `ChatWidgetView`.
        guard case let .widget(propsJSON) = row.payload else {
            return XCTFail("виджет должен быть строкой виджета, а не \(row.payload)")
        }
        XCTAssertEqual(try NewChatCore.JSONValue.parse(propsJSON),
                       try NewChatCore.JSONValue.parse(#"{"type":"card","title":"Погода","items":[{"title":"Утро","value":"12°"}]}"#))
    }

    /// Набор подтипов вида и набор моста — один и тот же
    /// `AgentComponentRegistry.drawnWidgetKinds`. Тест идёт по реестру, а не по
    /// списку в тесте: подтип, добавленный в вид (в этом наборе), сразу виден
    /// в ленте v1 без правки моста.
    func testDrawnWidgetKindsAreTheOnlyWidgetRows() throws {
        let drawn = AgentComponentRegistry.drawnWidgetKinds
        XCTAssertEqual(drawn.count, 15, "набор видов не должен молча сжиматься")
        for kind in AgentComponentKind.allCases {
            let block = """
            {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
             "component": "\(kind.rawValue)", "props": {"type": "\(kind.rawValue)"}}
            """
            let rows = ChatMessageV1RenderBridge.rows(for: try Self.message(blocks: [block]))
            XCTAssertEqual(rows.count, drawn.contains(kind) ? 1 : 0,
                           "подтип \(kind.rawValue): строка должна быть ровно у видов из набора")
            if case let .widget(propsJSON)? = rows.first?.payload {
                XCTAssertEqual(try NewChatCore.JSONValue.parse(propsJSON),
                               try NewChatCore.JSONValue.parse(#"{"type":"\#(kind.rawValue)"}"#))
            }
        }
    }

    // MARK: - HTML

    func testHtmlBlockBecomesRowForExistingHTMLView() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "html", "revision": 2, "status": "complete",
         "html": "<h1>Привет</h1>"}
        """#])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        XCTAssertEqual(rows.count, 1)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.blockType, "html")
        XCTAssertNil(row.format)
        XCTAssertEqual(row.revision, 2)
        // Тот же `ChatHTMLView` (песочница), что и на прежнем пути: страница
        // идёт строкой как есть, мост её не переписывает.
        XCTAssertEqual(row.payload, .html(html: "<h1>Привет</h1>"))
    }

    func testHtmlWithoutContentIsNotAccepted() throws {
        // Пустой html блоком не становится (§3 документа): сообщение не
        // принимается целиком, а не превращается в пустую строку ленты.
        XCTAssertNil(try Self.decode(blocks: [#"""
        {"block_id": "b-1", "type": "html", "revision": 1, "status": "complete",
         "html": "  \n "}
        """#]))
        XCTAssertNil(try Self.decode(blocks: [#"""
        {"block_id": "b-1", "type": "html", "revision": 1, "status": "complete",
         "data": {"html": "<b>x</b>"}}
        """#]))
    }

    func testWidgetComponentOutsideWhitelistGivesNoRow() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "hologram", "props": {"type": "hologram"}}
        """#])

        // Незнакомый компонент не рисуется и заглушки в ленте не даёт (§1.5).
        XCTAssertEqual(ChatMessageV1RenderBridge.rows(for: message).count, 0)
    }

    func testComponentNameThatIsNotAWidgetGivesNoRow() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "b-1", "type": "widget", "revision": 1, "status": "complete",
         "component": "html", "props": {"type": "html", "html": "<b>x</b>"}}
        """#])

        // Имя есть в общем реестре компонентов, но виджетом не рисуется:
        // белый список — только те подтипы, что есть у ChatWidgetView.
        XCTAssertEqual(ChatMessageV1RenderBridge.rows(for: message).count, 0)
    }

    // MARK: - Таблица

    func testTableBlockBetweenTextsKeepsOrderAndRaggedRows() throws {
        let message = try Self.message(blocks: [
            Self.textBlock(json: #"""
            {"block_id": "b-text-1", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "до"}
            """#),
            #"""
            {"block_id": "b-table", "type": "table", "revision": 4, "status": "complete",
             "header": ["Столбец", "Значение", "Комментарий"],
             "align": ["left", "center", "trailing"],
             "rows": [["a", "1", "x"], ["b"], ["", "2", "длинный"], [""]]}
            """#,
            Self.textBlock(json: #"""
            {"block_id": "b-text-2", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "после"}
            """#),
        ])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        // Таблица — известный блок: она не пропадает между текстами и не
        // переставляет соседей.
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.map(\.id.blockID), ["b-text-1", "b-table", "b-text-2"])
        XCTAssertEqual(rows.map(\.blockType), ["text", "table", "text"])
        XCTAssertEqual(rows[1].status, .complete)
        XCTAssertEqual(rows[1].revision, 4)
        // Данные доходят до строки как есть: шапка, явное выравнивание и
        // неровные строки, включая пустую. Мост ничего не дополняет и не
        // переставляет.
        XCTAssertEqual(rows[1].payload, .table(
            header: ["Столбец", "Значение", "Комментарий"],
            align: ["left", "center", "trailing"],
            rows: [["a", "1", "x"], ["b"], ["", "2", "длинный"], [""]]
        ))
        // Соседний текст не склеился с таблицей и не изменился.
        XCTAssertEqual(rows[0].payload, .text(content: "до", isStreaming: false))
        XCTAssertEqual(rows[2].payload, .text(content: "после", isStreaming: false))
    }

    func testTableWithoutAlignKeepsNilOnLiveBlock() throws {
        let message = try Self.message(status: "streaming", blocks: [#"""
        {"block_id": "b-live", "type": "table", "revision": 2, "status": "streaming",
         "header": ["A", "B"], "rows": []}
        """#])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        // Отсутствующий align — это nil контракта, а не выдуманное выравнивание;
        // пустой список строк таблицу не отменяет.
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.id.blockID, "b-live")
        XCTAssertEqual(rows.first?.blockType, "table")
        XCTAssertEqual(rows.first?.status, .streaming)
        XCTAssertEqual(rows.first?.revision, 2)
        XCTAssertEqual(rows.first?.payload, .table(header: ["A", "B"], align: nil, rows: []))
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

    func testUnknownCanonicalBlockProducesNoRow() throws {
        let message = try Self.message(blocks: [#"""
        {"block_id": "u-1", "type": "future-chart", "revision": 2, "status": "complete",
         "data": {"series": [1, 2, 3], "meta": {"keep": true}, "html": "<b>x</b>"}}
        """#])

        // Незнакомое не выдумываем: ни строки, ни заглушки, ни промежутка.
        XCTAssertTrue(ChatMessageV1RenderBridge.rows(for: message).isEmpty)
    }

    func testMessageOfUnknownBlocksOnlyHasNoRows() throws {
        let message = try Self.message(blocks: [
            #"{"block_id": "u-1", "type": "future-chart", "revision": 1, "status": "complete", "data": {}}"#,
            #"{"block_id": "u-2", "type": "chart_v7", "revision": 1, "status": "streaming", "data": {"html": "<b>x</b>"}}"#,
        ])

        XCTAssertTrue(ChatMessageV1RenderBridge.rows(for: message).isEmpty)
    }

    func testDeepUnknownPayloadProducesNoRowWithoutCrashing() throws {
        var payload = #"{"leaf": true}"#
        for _ in 0..<1500 { payload = "{\"n\":\(payload)}" }
        let block = """
        {"block_id": "deep", "type": "future-deep", "revision": 1, "status": "complete", "data": \(payload)}
        """
        let message = try Self.message(blocks: [block])

        XCTAssertTrue(ChatMessageV1RenderBridge.rows(for: message).isEmpty)
    }

    // MARK: - Шаг и размышление

    func testClosedStepNeverFallsBackToRunning() {
        for state in ["complete", "completed", "ok", "running", "future"] {
            XCTAssertEqual(ChatV1StepPresentation.resolve(state: state, blockStatus: .complete), .done)
        }
        XCTAssertEqual(ChatV1StepPresentation.resolve(state: "error", blockStatus: .complete), .error)
        XCTAssertEqual(ChatV1StepPresentation.resolve(state: "future", blockStatus: .streaming), .running)
        XCTAssertEqual(ChatV1StepPresentation.resolve(state: "done", blockStatus: .streaming), .done)
    }

    func testStepAndThinkingRowsKeepOrderBeforeText() throws {
        let message = try Self.message(blocks: [
            #"""
            {"block_id": "b-step", "type": "step", "revision": 2, "status": "complete",
             "title": "read", "state": "done", "detail": "Sources/Foo.swift"}
            """#,
            #"""
            {"block_id": "b-think", "type": "thinking", "revision": 1, "status": "complete",
             "content": "Сверяю файлы", "collapsed": true}
            """#,
            Self.textBlock(json: #"""
            {"block_id": "b-text", "type": "text", "revision": 1, "status": "complete",
             "format": "markdown", "content": "готово"}
            """#),
        ])

        let rows = ChatMessageV1RenderBridge.rows(for: message)
        // Типизированные step/thinking не пропадают и не переставляются:
        // порядок блоков сообщения сохраняется, текст остаётся третьим.
        XCTAssertEqual(rows.map(\.id.blockID), ["b-step", "b-think", "b-text"])
        XCTAssertEqual(rows.map(\.blockType), ["step", "thinking", "text"])
        XCTAssertEqual(rows.map(\.status), [.complete, .complete, .complete])
        XCTAssertEqual(rows[0].revision, 2)
        XCTAssertEqual(rows[0].payload, .step(title: "read", state: "done", detail: "Sources/Foo.swift", output: nil))
        XCTAssertEqual(rows[1].payload, .thinking(content: "Сверяю файлы", collapsed: true))
        XCTAssertEqual(rows[2].payload, .text(content: "готово", isStreaming: false))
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
        // Незнакомый блок между текстами места в ленте не занимает.
        XCTAssertEqual(rows.map(\.id.blockID), ["b-1", "b-3"])
        XCTAssertEqual(rows.map(\.blockType), ["text", "text"])
        // Текст блоков не склеивается и не редактируется мостом.
        XCTAssertEqual(rows[0].payload, .text(content: "первый", isStreaming: false))
        XCTAssertEqual(rows[1].payload, .text(content: "второй", isStreaming: false))
    }

    func testToolGroupSnapshotRendersOneStableRow() throws {
        let block = #"""
        {"block_id":"group-a","type":"tool_group","revision":1,"status":"complete",
         "data":{"group_id":"group-a","title":"Инструменты","status":"running",
         "total":10,"completed":2,"duration_ms":2400,"summary":"Выполнено 2 из 10 инструментов",
         "tools":[{"id":"call-a","name":"read","status":"running","args":"path","output":"partial"}]}}
        """#
        let message = try Self.message(blocks: [block])
        let row = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: message).first)
        XCTAssertEqual(row.id.blockID, "group-a")
        XCTAssertEqual(row.blockType, "tool_group")
        XCTAssertEqual(row.toolGroup?.total, 10)
        XCTAssertEqual(row.toolGroup?.completed, 2)
        XCTAssertEqual(row.toolGroup?.summary, "Выполнено 2 из 10 инструментов")
        XCTAssertEqual(row.toolGroup?.tools.first?.args, "path")
        XCTAssertEqual(row.toolGroup?.tools.first?.output, "partial")
        let restored = try XCTUnwrap(ChatMessageV1(json: NewChatCore.JSONValue.parse(message.jsonData)))
        XCTAssertEqual(ChatMessageV1RenderBridge.rows(for: restored), [row])
        let updated = block.replacingOccurrences(of: "\"revision\":1", with: "\"revision\":2")
            .replacingOccurrences(of: "\"completed\":2", with: "\"completed\":3")
        let next = try XCTUnwrap(ChatMessageV1RenderBridge.rows(for: Self.message(blocks: [updated])).first)
        XCTAssertEqual(row.id, next.id)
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

    /// Разбор без XCTUnwrap: отказ сообщения — это ожидаемый результат, а не
    /// провал самого теста.
    private static func decode(blocks: [String]) throws -> ChatMessageV1? {
        let json = """
        {"schema_version": 1, "conversation_id": "conv", "message_id": "msg",
         "revision": 1, "event_seq": 0, "role": "assistant", "status": "complete",
         "origin": {"kind": "assistant", "run_id": null, "input_message_id": null},
         "blocks": [\(blocks.joined(separator: ","))]}
        """
        return ChatMessageV1(json: try NewChatCore.JSONValue.parse(json))
    }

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
