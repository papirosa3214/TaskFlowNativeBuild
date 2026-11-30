import XCTest
// В тестовом бандле (`TaskFlowTests`) код приложения приходит модулем; стенд
// (`Tools/test_tool_result_artifact.py`) компилирует исходники напрямую, и
// модуля `TaskFlow` там нет — поэтому импорт под условием.
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Полный вывод инструмента (MAK-160): разбор идентификатора артефакта из
/// сводки шага и склейка кусков по `offset`/`next_offset`. Сети и UI здесь нет.
final class ToolResultArtifactTests: XCTestCase {

    // MARK: - Разбор идентификатора

    func testIDFromServerSummary() {
        let summary = "[вывод host_bash/bash: текстовая часть 802000 символов, в контекст отданы начало и конец]\n"
            + "Полный текст сохранён на сервере: артефакт 4f3c1d9a8b7e6f5d4c3b2a19 (802000 симв.), срок хранения 7 дней. "
            + "Нужна середина или конкретное место — зови taskflow_tool_result с этим id: query ищет по всему выводу, offset и limit читают кусок."
        XCTAssertEqual(ToolResultArtifact.id(in: summary), "4f3c1d9a8b7e6f5d4c3b2a19")
    }

    func testIDToleratesWrapping() {
        XCTAssertEqual(ToolResultArtifact.id(in: "артефакт `4f3c1d9a8b7e6f5d4c3b2a19`"), "4f3c1d9a8b7e6f5d4c3b2a19")
        XCTAssertEqual(ToolResultArtifact.id(in: "Артефакт: 4F3C1D9A8B7E6F5D4C3B2A19"), "4f3c1d9a8b7e6f5d4c3b2a19")
    }

    func testNoIDWhenOutputWasNotSaved() {
        // «НЕ сохранён» — значит читать нечего, и действия быть не должно.
        XCTAssertNil(ToolResultArtifact.id(in: "Полный вывод НЕ сохранён (превышен предел вывода): доступен только показанный фрагмент."))
    }

    func testNoIDWhenTextHasNoArtifact() {
        XCTAssertNil(ToolResultArtifact.id(in: nil))
        XCTAssertNil(ToolResultArtifact.id(in: ""))
        XCTAssertNil(ToolResultArtifact.id(in: "Просто ответ роли без ссылки на артефакт"))
        // Шестнадцать символов — не идентификатор.
        XCTAssertNil(ToolResultArtifact.id(in: "артефакт 0123456789abcdef"))
    }

    func testNoIDWhenHexRunIsLonger() {
        // 25 символов подряд — это не артефакт, а hex-хвост: отрезать первые
        // 24 значило бы открыть шторку с чужим id.
        XCTAssertNil(ToolResultArtifact.id(in: "артефакт 0123456789abcdef012345678"))
        // 24 символа внутри более длинного слова тоже не годятся.
        XCTAssertNil(ToolResultArtifact.id(in: "секрет0123456789abcdef01234567"))
    }

    // MARK: - Идентификатор из шага (ответ и сводка)

    func testStepIDComesFromOutput() {
        // Ответ шага — главное место ссылки: сервер кладёт в него первые
        // символы вывода, а сводка с id приходит там же.
        let output = "готово\nПолный текст сохранён: артефакт 4f3c1d9a8b7e6f5d4c3b2a19 (802000 симв.)"
        XCTAssertEqual(ToolResultArtifact.id(output: output, detail: "bash ./deploy.sh"),
                       "4f3c1d9a8b7e6f5d4c3b2a19")
    }

    func testStepIDComesFromDetailWhenOutputHasNone() {
        // Старое сообщение или шаг без ответа: ссылка осталась в сводке.
        XCTAssertEqual(
            ToolResultArtifact.id(output: nil, detail: "артефакт 4f3c1d9a8b7e6f5d4c3b2a19"),
            "4f3c1d9a8b7e6f5d4c3b2a19"
        )
    }

    func testStepWithoutArtifactGivesNoID() {
        // Ни ответа, ни ссылки — действия «Полный вывод» быть не должно.
        XCTAssertNil(ToolResultArtifact.id(output: nil, detail: nil))
        XCTAssertNil(ToolResultArtifact.id(output: "", detail: ""))
        XCTAssertNil(ToolResultArtifact.id(output: "Read 12 lines", detail: "Sources/Foo.swift"))
    }

    func testStepOutputWinsOverDetail() {
        // Ссылки в двух местах быть не должно, но если обе есть — берём ответ:
        // он ближе к самому выводу.
        let output = "артефакт 4f3c1d9a8b7e6f5d4c3b2a19"
        let detail = "артефакт 0123456789abcdef01234567"
        XCTAssertEqual(ToolResultArtifact.id(output: output, detail: detail), "4f3c1d9a8b7e6f5d4c3b2a19")
    }

    // MARK: - Ответ сервера

    func testChunkDecodesSnakeCase() throws {
        let json = """
        {"id":"4f3c1d9a8b7e6f5d4c3b2a19","tool":"host_bash","operation":"bash","chars":802000,
         "saved_at":1700000000,"offset":0,"text":"начало","next_offset":20000}
        """
        let chunk = try JSONDecoder().decode(ToolResultChunk.self, from: Data(json.utf8))
        XCTAssertEqual(chunk.id, "4f3c1d9a8b7e6f5d4c3b2a19")
        XCTAssertEqual(chunk.tool, "host_bash")
        XCTAssertEqual(chunk.operation, "bash")
        XCTAssertEqual(chunk.chars, 802000)
        XCTAssertEqual(chunk.offset, 0)
        XCTAssertEqual(chunk.text, "начало")
        XCTAssertEqual(chunk.nextOffset, 20000)
    }

    func testChunkDecodesLastPageAndMissingTool() throws {
        let json = """
        {"id":"4f3c1d9a8b7e6f5d4c3b2a19","tool":null,"operation":null,"chars":10,"offset":6,
         "text":"конец","next_offset":null}
        """
        let chunk = try JSONDecoder().decode(ToolResultChunk.self, from: Data(json.utf8))
        XCTAssertNil(chunk.tool)
        XCTAssertNil(chunk.operation)
        XCTAssertNil(chunk.nextOffset)
    }

    // MARK: - Склейка кусков

    func testReaderStitchesChunksByNextOffset() {
        var reader = ToolResultArtifactText(id: "abc")
        XCTAssertEqual(reader.nextOffset, 0)
        XCTAssertEqual(reader.loadedRange, nil)

        XCTAssertTrue(reader.append(chunk(offset: 0, text: "начало", chars: 10, next: 4)))
        XCTAssertEqual(reader.text, "начало")
        XCTAssertEqual(reader.totalChars, 10)
        XCTAssertEqual(reader.nextOffset, 4)
        XCTAssertFalse(reader.isComplete)
        XCTAssertEqual(reader.loadedRange, 1...4)

        XCTAssertTrue(reader.append(chunk(offset: 4, text: "КОНЕЦ", chars: 10, next: nil)))
        XCTAssertEqual(reader.text, "началоКОНЕЦ")
        XCTAssertTrue(reader.isComplete)
        XCTAssertEqual(reader.loadedRange, 1...10)
    }

    func testReaderRejectsForeignChunk() {
        var reader = ToolResultArtifactText(id: "abc")
        XCTAssertTrue(reader.append(chunk(offset: 0, text: "начало", chars: 10, next: 4)))

        // Чужой артефакт.
        let foreign = ToolResultChunk(id: "zzz", tool: nil, operation: nil,
                                      chars: 10, offset: 4, text: "чужой", nextOffset: nil)
        XCTAssertFalse(reader.append(foreign))
        // Не то смещение: повтор того же куска не должен задваивать текст.
        XCTAssertFalse(reader.append(chunk(offset: 0, text: "начало", chars: 10, next: 4)))
        // Смещение вперёд: середина вывода потерялась бы — не принимаем.
        XCTAssertFalse(reader.append(chunk(offset: 8, text: "хвост", chars: 10, next: nil)))

        XCTAssertEqual(reader.text, "начало")
        XCTAssertEqual(reader.nextOffset, 4)
        XCTAssertTrue(reader.append(chunk(offset: 4, text: "конец", chars: 10, next: nil)))
        XCTAssertEqual(reader.text, "началоконец")
    }

    func testReaderRejectsChunkAfterEnd() {
        var reader = ToolResultArtifactText(id: "abc")
        XCTAssertTrue(reader.append(chunk(offset: 0, text: "всё", chars: 3, next: nil)))
        XCTAssertTrue(reader.isComplete)
        XCTAssertFalse(reader.append(chunk(offset: 3, text: "лишнее", chars: 3, next: nil)))
        XCTAssertEqual(reader.text, "всё")
    }

    // MARK: - Подпись диапазона

    func testLoadedRangeStartsAtOneAndStopsAtTotal() {
        var reader = ToolResultArtifactText(id: "abc")
        XCTAssertNil(reader.loadedRange)
        XCTAssertTrue(reader.append(chunk(offset: 0, text: "", chars: 0, next: nil)))
        XCTAssertNil(reader.loadedRange)
        // Сервер вернул кусок меньше тотала: на экране ровно прочитанное.
        var partial = ToolResultArtifactText(id: "abc")
        XCTAssertTrue(partial.append(chunk(offset: 0, text: "x", chars: 802000, next: 20000)))
        XCTAssertEqual(partial.loadedRange, 1...20000)
    }

    private func chunk(offset: Int, text: String, chars: Int, next: Int?) -> ToolResultChunk {
        ToolResultChunk(id: "abc", tool: "host_bash", operation: "bash",
                        chars: chars, offset: offset, text: text, nextOffset: next)
    }
}
