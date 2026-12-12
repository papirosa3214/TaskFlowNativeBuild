import XCTest

/// Программа таблицы для SDK OpenUI (владелец 12.12.2026).
///
/// Программа — единственный вход рендера таблицы в чате. Тест держит три
/// свойства: форма `root = Table([...],[...])`, JSON-экранирование ячеек и
/// то, что серверный `align` в программу не попадает (выравнивание считает SDK).
final class ChatV1TableProgramTests: XCTestCase {

    func testPlainTableProgram() {
        let program = ChatV1TableProgram.make(header: ["Месяц", "Выручка"],
                                              rows: [["Янв", "40"], ["Фев", "65"]])
        XCTAssertEqual(program,
                       "root = Table([\"Месяц\",\"Выручка\"],[[\"Янв\",\"40\"],[\"Фев\",\"65\"]])")
    }

    func testQuotesAndNewlinesAreEscaped() {
        let program = ChatV1TableProgram.make(header: ["Роль"], rows: [["сказал \"да\"\nи ушёл"]])
        XCTAssertTrue(program.contains("сказал \\\"да\\\"\\nи ушёл"), program)
    }

    func testEmptyTableStaysValid() {
        XCTAssertEqual(ChatV1TableProgram.make(header: [], rows: []), "root = Table([],[])")
    }
}
