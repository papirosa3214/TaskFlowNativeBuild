import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Отпечаток содержимого таблицы (аудит 19.11.2026).
///
/// Кэши таблицы (`ChatTableView`, `ChatMarkdownTableView`) держатся на том, что
/// отпечаток зависит только от содержимого: та же таблица после повторного
/// разбора даёт тот же отпечаток, изменённая — другой. Иначе кэш либо
/// промахивается всегда, либо отдаёт чужую таблицу.
final class TableContentFingerprintTests: XCTestCase {

    // MARK: - `ChatTable.contentFingerprint`

    private func table(
        header: [String] = ["Роль", "Задача"],
        alignments: [ChatTable.Alignment] = [.leading, .leading],
        rows: [[String]] = [["Оркестратор", "свести"]],
        headerRuns: [[RichRun]]? = nil,
        rowRuns: [[[RichRun]]]? = nil
    ) -> ChatTable {
        ChatTable(
            header: header,
            alignments: alignments,
            rows: rows,
            headerRuns: headerRuns,
            rowRuns: rowRuns
        )
    }

    /// Та же таблица, собранная заново, — тот же отпечаток.
    func testSameTableHasSameFingerprint() {
        XCTAssertEqual(table().contentFingerprint, table().contentFingerprint)
    }

    /// Другой текст ячейки — другой отпечаток.
    func testChangedCellChangesFingerprint() {
        XCTAssertNotEqual(table(rows: [["Оркестратор", "свести"]]).contentFingerprint,
                          table(rows: [["Оркестратор", "развести"]]).contentFingerprint)
    }

    /// Шапка — тоже содержимое таблицы.
    func testChangedHeaderChangesFingerprint() {
        XCTAssertNotEqual(table(header: ["Роль", "Задача"]).contentFingerprint,
                          table(header: ["Роль", "Дело"]).contentFingerprint)
    }

    /// Выравнивание меняет вид таблицы, значит и отпечаток.
    func testAlignmentsChangeFingerprint() {
        XCTAssertNotEqual(table(alignments: [.leading, .leading]).contentFingerprint,
                          table(alignments: [.leading, .trailing]).contentFingerprint)
    }

    /// Серверная разметка ячеек входит в отпечаток: тот же текст жирным —
    /// это другая таблица.
    func testServerRunsChangeFingerprint() {
        let plain = table()
        let marked = table(
            headerRuns: [[RichRun(text: "Роль", bold: true)], [RichRun(text: "Задача")]],
            rowRuns: [[[RichRun(text: "Оркестратор")], [RichRun(text: "свести", code: true)]]]
        )
        XCTAssertNotEqual(plain.contentFingerprint, marked.contentFingerprint)
    }

    /// Лишняя строка — другой отпечаток, даже если первая строка та же.
    func testExtraRowChangesFingerprint() {
        XCTAssertNotEqual(table(rows: [["Оркестратор", "свести"]]).contentFingerprint,
                          table(rows: [["Оркестратор", "свести"], ["Разработчик", "собрать"]]).contentFingerprint)
    }

    // MARK: - `Array<NoteTableRow>.tableContentFingerprint`

    private func rows(_ cells: [[(String, Bool)]], bold: Bool = false) -> [NoteTableRow] {
        cells.map { row in
            NoteTableRow(cells: row.map { text, isHeader in
                NoteTableCell(runs: [RichRun(text: text, bold: bold)], isHeader: isHeader)
            })
        }
    }

    /// Повторный разбор (новые `id` у строк и ячеек) — тот же отпечаток.
    func testReparsedRowsKeepFingerprint() {
        let first = rows([[("Роль", true), ("Задача", true)], [("Оркестратор", false), ("свести", false)]])
        let reparsed = rows([[("Роль", true), ("Задача", true)], [("Оркестратор", false), ("свести", false)]])
        XCTAssertEqual(first.tableContentFingerprint, reparsed.tableContentFingerprint)
    }

    /// Другой текст ячейки — другой отпечаток.
    func testChangedRowsChangeFingerprint() {
        XCTAssertNotEqual(rows([[("Роль", true)], [("свести", false)]]).tableContentFingerprint,
                          rows([[("Роль", true)], [("развести", false)]]).tableContentFingerprint)
    }

    /// Разметка ячейки входит в отпечаток.
    func testRowMarksChangeFingerprint() {
        XCTAssertNotEqual(rows([[("Роль", true)], [("свести", false)]]).tableContentFingerprint,
                          rows([[("Роль", true)], [("свести", false)]], bold: true).tableContentFingerprint)
    }

    /// Признак шапки входит в отпечаток: шапка рисуется другим шрифтом.
    func testHeaderFlagChangesFingerprint() {
        XCTAssertNotEqual(rows([[("Роль", true)]]).tableContentFingerprint,
                          rows([[("Роль", false)]]).tableContentFingerprint)
    }

    /// Разное деление строк на ячейки не склеивается в один отпечаток.
    func testCellBoundariesKeepFingerprintsApart() {
        XCTAssertNotEqual(rows([[("а", false), ("б", false)]]).tableContentFingerprint,
                          rows([[("аб", false)]]).tableContentFingerprint)
    }
}
