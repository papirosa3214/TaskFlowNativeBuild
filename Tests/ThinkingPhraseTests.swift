import Foundation
import XCTest
@testable import TaskFlow

/// Ключевая фраза живого размышления рядом со словом «Думает».
/// Логика чистая, поэтому проверяется на хосте стендом
/// `Tools/test_chat_composer_work_status.py` (без симулятора).
final class ThinkingPhraseTests: XCTestCase {
    /// Показывается последняя законченная фраза, а не первая.
    func testTakesLastFinishedSentence() {
        XCTAssertEqual(
            ThinkingPhrase.live("Смотрю файл. Проверяю вызовы ролей. Думаю дальше"),
            "Проверяю вызовы ролей."
        )
    }

    /// Недописанный хвост не мигает на каждом слове.
    func testIgnoresUnfinishedTail() {
        XCTAssertEqual(ThinkingPhrase.live("Смотрю файл. Думаю дальш"), "Смотрю файл.")
        XCTAssertEqual(ThinkingPhrase.live("Смотрю файл"), "")
    }

    /// Разметка в живой строке не читается.
    func testStripsMarkdown() {
        XCTAssertEqual(ThinkingPhrase.live("**Готово.** Правлю"), "Готово.")
        XCTAssertEqual(ThinkingPhrase.live("`bash` и ~~старое~~. Дальше"), "bash и старое.")
    }

    /// Переход строки тоже завершает фразу.
    func testNewlineEndsSentence() {
        XCTAssertEqual(ThinkingPhrase.live("Первая строка\nВторая строка\nтретья"), "Вторая строка")
    }

    /// Длинная фраза обрезается, чтобы строка шага не росла.
    func testLongPhraseIsClipped() {
        let long = String(repeating: "слово ", count: 60) + "конец."
        let phrase = ThinkingPhrase.live(long)
        XCTAssertLessThanOrEqual(phrase.count, ThinkingPhrase.maxLength)
        XCTAssertTrue(phrase.hasSuffix("…"))
    }

    /// Пустое размышление — пустая фраза, а не заглушка.
    func testEmptyInput() {
        XCTAssertEqual(ThinkingPhrase.live(nil), "")
        XCTAssertEqual(ThinkingPhrase.live(""), "")
        XCTAssertEqual(ThinkingPhrase.live("   "), "")
    }
}
