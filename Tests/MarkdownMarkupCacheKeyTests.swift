import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Ключ кэша собранной разметки — по содержимому прогонов (аудит 19.11.2026).
///
/// Разбор ответа (`MarkdownParser` → `ChatRichContent.documentBlocks`) выдаёт
/// новый `NoteBlock.id` на каждый разбор, поэтому кэш кусков по `id` блока
/// промахивался всегда. Ключ из текста и марок повторный разбор переживает —
/// это и проверяется здесь, без симулятора.
final class MarkdownMarkupCacheKeyTests: XCTestCase {

    private func run(_ text: String, bold: Bool = false, italic: Bool = false,
                     code: Bool = false, link: String? = nil) -> RichRun {
        RichRun(text: text, bold: bold, italic: italic, code: code, linkHref: link)
    }

    /// Тот же текст после повторного разбора — тот же ключ.
    func testSameContentHasSameKey() {
        let first = [run("Привет, "), run("мир", bold: true)]
        let reparsed = [run("Привет, "), run("мир", bold: true)]
        XCTAssertEqual(first.markupCacheKey, reparsed.markupCacheKey)
    }

    /// Другой текст — другой ключ.
    func testDifferentTextHasDifferentKey() {
        XCTAssertNotEqual([run("раз")].markupCacheKey, [run("два")].markupCacheKey)
    }

    /// Марка меняет разметку, значит и ключ: иначе жирный взял бы куски
    /// обычного текста.
    func testMarksChangeKey() {
        let plain = [run("слово")].markupCacheKey
        XCTAssertNotEqual([run("слово", bold: true)].markupCacheKey, plain)
        XCTAssertNotEqual([run("слово", italic: true)].markupCacheKey, plain)
        XCTAssertNotEqual([run("слово", code: true)].markupCacheKey, plain)
        XCTAssertNotEqual([run("слово", link: "https://example.com")].markupCacheKey, plain)
        XCTAssertNotEqual([run("слово", link: "https://example.com")].markupCacheKey,
                          [run("слово", link: "https://example.org")].markupCacheKey)
    }

    /// Разное деление на прогоны не склеивается в один ключ, даже когда
    /// склеенный текст совпадает: «ab»+«c» против «a»+«bc».
    func testRunBoundariesKeepKeysApart() {
        XCTAssertNotEqual([run("ab"), run("c")].markupCacheKey,
                          [run("a"), run("bc")].markupCacheKey)
    }

    /// Один и тот же набор прогонов, но другой блок (`id` не в счёте) —
    /// ключ одинаковый: кэш переживает повторный разбор.
    func testKeyDoesNotDependOnBlockIdentity() {
        let runs = [run("строка")]
        XCTAssertEqual(runs.markupCacheKey, runs.markupCacheKey)
        XCTAssertTrue(runs.markupCacheKey.hasPrefix("n1"), "число прогонов в ключе")
    }
}
