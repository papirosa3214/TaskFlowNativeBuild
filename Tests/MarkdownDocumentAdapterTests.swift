import XCTest
@testable import TaskFlow

/// Целевые тесты `MarkdownDocumentAdapter.blocks` — преобразование
/// Markdown-блоков в блоки чтения документа (MAK-199).
///
/// Парсер (`MarkdownParser`) проверяется отдельно в `MarkdownParserTests`;
/// здесь фиксируется именно контракт адаптера: какой `DocumentContentBlock`
/// получается из каждого вида блока и что ничего не теряется по дороге.
final class MarkdownDocumentAdapterTests: XCTestCase {

    // MARK: - Пустой ввод

    func testEmptyInputYieldsSingleEmptyParagraph() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "")
        XCTAssertEqual(blocks.count, 1)
        guard case let .paragraph(runs) = blocks[0] else {
            return XCTFail("Пустой документ должен давать один пустой параграф")
        }
        XCTAssertTrue(runs.isEmpty)
    }

    func testWhitespaceOnlyInputYieldsSingleEmptyParagraph() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "  \n\n\t\n   ")
        XCTAssertEqual(blocks.count, 1)
        guard case .paragraph = blocks[0] else {
            return XCTFail("Пробелы не должны превращаться в блоки")
        }
    }

    func testWhitespaceBetweenBlocksIsNotRendered() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "\n\n# Заголовок\n\n\n\nтекст\n\n")
        XCTAssertEqual(blocks.count, 2)
        guard case .heading(level: 1, runs: _) = blocks[0] else {
            return XCTFail("Первым должен быть заголовок")
        }
        guard case .paragraph = blocks[1] else {
            return XCTFail("Вторым должен быть параграф")
        }
    }

    // MARK: - Заголовки

    func testHeadingLevelsOneThroughThreeMapDirectly() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        # Один

        ## Два

        ### Три
        """)
        XCTAssertEqual(blocks.count, 3)
        let levels: [Int] = blocks.compactMap { block in
            guard case let .heading(level, _) = block else { return nil }
            return level
        }
        XCTAssertEqual(levels, [1, 2, 3])
        let texts = blocks.compactMap { block -> String? in
            guard case let .heading(_, runs) = block else { return nil }
            return runs.map(\.text).joined()
        }
        XCTAssertEqual(texts, ["Один", "Два", "Три"])
    }

    func testDeepHeadingIsClampedToThreeAndStaysHeading() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "###### Глубокий")
        guard case let .heading(level, runs) = blocks.first else {
            return XCTFail("H4–H6 должны оставаться заголовком")
        }
        XCTAssertEqual(level, 3)
        XCTAssertEqual(runs.map(\.text).joined(), "Глубокий")
    }

    func testHashWithoutSpaceIsNotAHeading() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "#хештег без пробела")
        guard case let .paragraph(runs) = blocks.first else {
            return XCTFail("# без пробела — не заголовок")
        }
        XCTAssertEqual(runs.map(\.text).joined(), "#хештег без пробела")
    }

    func testHashOnlyLineBecomesParagraph() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "###")
        guard case .paragraph = blocks.first else {
            return XCTFail("Ряд решёток без текста — параграф")
        }
    }

    func testHeadingKeepsInlineMarks() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "## Заголовок с `кодом`")
        guard case let .heading(level: 2, runs: headingRuns) = blocks.first else {
            return XCTFail("Должен быть заголовок второго уровня")
        }
        XCTAssertTrue(headingRuns.contains { $0.text == "кодом" && $0.code })
    }

    // MARK: - Списки

    func testAllBulletMarkersMapToBulletKind() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        - дефис
        * звёздочка
        + плюс
        """)
        XCTAssertEqual(blocks.count, 3)
        for (index, expected) in ["дефис", "звёздочка", "плюс"].enumerated() {
            guard case let .listItem(kind: .bullet, depth: 0, runs: runs) = blocks[index] else {
                return XCTFail("Пункт \(index) должен быть маркированным")
            }
            XCTAssertEqual(runs.map(\.text).joined(), expected)
        }
    }

    func testNestedBulletsGetDepthFromTwoSpaceIndent() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        - уровень ноль
          - уровень один
            - уровень два
        """)
        XCTAssertEqual(blocks.count, 3)
        let depths: [Int] = blocks.compactMap { block in
            guard case let .listItem(kind: .bullet, depth: depth, runs: _) = block else { return nil }
            return depth
        }
        XCTAssertEqual(depths, [0, 1, 2])
    }

    func testOrderedListSupportsDotAndParenSyntax() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        1. первый
        2) второй
        10. десятый
        """)
        XCTAssertEqual(blocks.count, 3)
        let texts = blocks.compactMap { block -> String? in
            guard case let .listItem(kind: .ordered, depth: 0, runs: runs) = block else { return nil }
            return runs.map(\.text).joined()
        }
        XCTAssertEqual(texts, ["первый", "второй", "десятый"])
    }

    func testTaskListTracksCheckedStateCase() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        - [ ] не сделано
        - [x] сделано
        - [X] тоже сделано
        """)
        XCTAssertEqual(blocks.count, 3)
        let states: [Bool] = blocks.compactMap { block in
            guard case let .listItem(kind: .task(checked: checked), depth: 0, runs: _) = block else { return nil }
            return checked
        }
        XCTAssertEqual(states, [false, true, true])
    }

    func testListItemInlineMarksArePreserved() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "- **жирный** [ссылка](https://example.com)")
        guard case let .listItem(kind: .bullet, depth: 0, runs: runs) = blocks.first else {
            return XCTFail("Должен быть маркированный пункт")
        }
        XCTAssertTrue(runs.contains { $0.text == "жирный" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "ссылка" && $0.linkHref == "https://example.com" })
    }

    // MARK: - Цитата

    func testAdjacentQuoteLinesMergeIntoOneQuote() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        > первая строка
        > **вторая**
        """)
        XCTAssertEqual(blocks.count, 1)
        guard case let .quote(runs) = blocks[0] else {
            return XCTFail("Соседние `>` должны слиться в одну цитату")
        }
        XCTAssertEqual(runs.map(\.text).joined(), "первая строка\nвторая")
        XCTAssertTrue(runs.contains { $0.text == "вторая" && $0.bold })
    }

    func testQuotesSeparatedByBlankLineStaySeparate() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "> один\n\n> два")
        XCTAssertEqual(blocks.count, 2)
        XCTAssertTrue(blocks.allSatisfy { block in
            if case .quote = block { return true }
            return false
        })
    }

    // MARK: - Код

    func testCodeBlockKeepsLanguageAndMultilineText() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        ```swift
        let a = 1
        let b = 2
        ```
        """)
        guard case let .code(text, language) = blocks.first else {
            return XCTFail("Должен быть блок кода")
        }
        XCTAssertEqual(language, "swift")
        XCTAssertEqual(text, "let a = 1\nlet b = 2")
    }

    func testCodeBlockWithoutLanguageHasNilLanguage() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "```\nplain\n```")
        guard case let .code(text, language) = blocks.first else {
            return XCTFail("Должен быть блок кода без языка")
        }
        XCTAssertNil(language)
        XCTAssertEqual(text, "plain")
    }

    func testCodeBlockContentIsLiteralMarkdown() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        ```
        **не жирный** и `не код`, [не ссылка](x)
        ```
        """)
        guard case let .code(text, _) = blocks.first else {
            return XCTFail("Должен быть блок кода")
        }
        XCTAssertEqual(text, "**не жирный** и `не код`, [не ссылка](x)")
    }

    func testEmptyCodeBlockProducesEmptyCodeText() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "```\n```")
        guard case let .code(text, language) = blocks.first else {
            return XCTFail("Пустой блок кода — всё равно блок кода")
        }
        XCTAssertEqual(text, "")
        XCTAssertNil(language)
    }

    // MARK: - Горизонтальная линия

    func testHorizontalRuleVariants() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "---\n\n***\n\n___")
        XCTAssertEqual(blocks.count, 3)
        XCTAssertTrue(blocks.allSatisfy { block in
            if case .horizontalRule = block { return true }
            return false
        })
    }

    func testTwoDashLineIsParagraphNotRule() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "--")
        guard case .paragraph = blocks.first else {
            return XCTFail("Два дефиса — обычный текст, линия начинается с трёх")
        }
    }

    // MARK: - Таблица

    func testTableMapsHeaderRowsAndMarks() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        | Имя | Значение |
        | --- | --- |
        | Альфа | **бета** |
        """)
        guard case let .table(rows) = blocks.first else {
            return XCTFail("Должна быть таблица")
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows[0].cells.allSatisfy(\.isHeader))
        XCTAssertEqual(rows[0].cells.map(\.plainText), ["Имя", "Значение"])
        XCTAssertFalse(rows[1].cells.contains { $0.isHeader })
        XCTAssertTrue(rows[1].cells[1].runs.contains { $0.text == "бета" && $0.bold })
    }

    func testTableRowLengthIsNormalizedToHeaderWidth() {
        let blocks = MarkdownDocumentAdapter.blocks(from: """
        | A | B |
        | --- | --- |
        | только одна |
        | x | y | лишняя |
        """)
        guard case let .table(rows) = blocks.first else {
            return XCTFail("Должна быть таблица")
        }
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1].cells.count, 2)
        XCTAssertEqual(rows[1].cells[1].plainText, "")
        XCTAssertEqual(rows[2].cells.count, 2)
        XCTAssertEqual(rows[2].cells.map(\.plainText), ["x", "y"])
    }

    // MARK: - Параграфы и порядок

    func testParagraphLinesJoinIntoSingleBlock() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "первая строка\nвторая строка")
        XCTAssertEqual(blocks.count, 1)
        guard case let .paragraph(runs) = blocks[0] else {
            return XCTFail("Строки без пустой прослойки — один параграф")
        }
        XCTAssertEqual(runs.map(\.text).joined(), "первая строка\nвторая строка")
    }

    func testBlankLineSplitsParagraphs() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "первый\n\nвторой")
        XCTAssertEqual(blocks.count, 2)
        let texts = blocks.compactMap { block -> String? in
            guard case let .paragraph(runs) = block else { return nil }
            return runs.map(\.text).joined()
        }
        XCTAssertEqual(texts, ["первый", "второй"])
    }

    func testMixedDocumentKeepsBlockOrder() {
        let markdown = """
        ## План

        Текст с [ссылкой](https://example.com) и `кодом`.

        - пункт

        > цитата

        ---
        """
        let blocks = MarkdownDocumentAdapter.blocks(from: markdown)

        guard blocks.count == 5 else {
            return XCTFail("Ожидалось 5 блоков, получено \(blocks.count)")
        }
        guard case .heading(level: 2, _) = blocks[0] else { return XCTFail("0 — заголовок") }
        guard case .paragraph(let paragraphRuns) = blocks[1] else { return XCTFail("1 — параграф") }
        XCTAssertTrue(paragraphRuns.contains { $0.linkHref == "https://example.com" })
        XCTAssertTrue(paragraphRuns.contains { $0.code })
        guard case .listItem(kind: .bullet, _, _) = blocks[2] else { return XCTFail("2 — пункт") }
        guard case .quote = blocks[3] else { return XCTFail("3 — цитата") }
        guard case .horizontalRule = blocks[4] else { return XCTFail("4 — линия") }
    }

    // MARK: - Инлайн

    func testInlineMarksAcrossParagraph() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "**жирный** *курсив* ~~зачёркнутый~~ `код`")
        guard case let .paragraph(runs) = blocks.first else {
            return XCTFail("Должен быть параграф")
        }
        XCTAssertTrue(runs.contains { $0.text == "жирный" && $0.bold })
        XCTAssertTrue(runs.contains { $0.text == "курсив" && $0.italic })
        XCTAssertTrue(runs.contains { $0.text == "зачёркнутый" && $0.strike })
        XCTAssertTrue(runs.contains { $0.text == "код" && $0.code })
    }

    func testEscapedMarkersStayLiteral() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "\\*не курсив\\* и \\`не код\\`")
        guard case let .paragraph(runs) = blocks.first else {
            return XCTFail("Должен быть параграф")
        }
        XCTAssertEqual(runs.map(\.text).joined(), "*не курсив* и `не код`")
        XCTAssertFalse(runs.contains { $0.italic || $0.code })
    }

    func testUnclosedInlineMarkersAreNotSwallowed() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "два **звёздочки и `один бэктик")
        guard case let .paragraph(runs) = blocks.first else {
            return XCTFail("Незакрытая разметка — обычный текст")
        }
        XCTAssertEqual(runs.map(\.text).joined(), "два **звёздочки и `один бэктик")
        XCTAssertFalse(runs.contains { $0.bold || $0.code })
    }

    func testLinkWithoutLabelProducesNoRuns() {
        let blocks = MarkdownDocumentAdapter.blocks(from: "[](https://example.com)")
        guard case let .paragraph(runs) = blocks.first else {
            return XCTFail("Должен быть параграф")
        }
        XCTAssertTrue(runs.isEmpty)
    }
}
