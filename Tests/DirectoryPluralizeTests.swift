import XCTest
@testable import TaskFlow

/// Целевые тесты общего склонения `DirectoryPluralize` (MAK-200).
/// Проверяем всё правило и его использования: исключение 11–14, последнюю
/// цифру и четыре слова, которые раньше были отдельными копиями.
final class DirectoryPluralizeTests: XCTestCase {

    func testTaskWord() {
        XCTAssertEqual(DirectoryPluralize.taskWord(0), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(1), "задача")
        XCTAssertEqual(DirectoryPluralize.taskWord(2), "задачи")
        XCTAssertEqual(DirectoryPluralize.taskWord(4), "задачи")
        XCTAssertEqual(DirectoryPluralize.taskWord(5), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(11), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(14), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(21), "задача")
        XCTAssertEqual(DirectoryPluralize.taskWord(22), "задачи")
        XCTAssertEqual(DirectoryPluralize.taskWord(101), "задача")
        XCTAssertEqual(DirectoryPluralize.taskWord(111), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(112), "задач")
        XCTAssertEqual(DirectoryPluralize.taskWord(121), "задача")
    }

    func testDocumentWord() {
        XCTAssertEqual(DirectoryPluralize.documentWord(1), "документ")
        XCTAssertEqual(DirectoryPluralize.documentWord(2), "документа")
        XCTAssertEqual(DirectoryPluralize.documentWord(5), "документов")
        XCTAssertEqual(DirectoryPluralize.documentWord(12), "документов")
        XCTAssertEqual(DirectoryPluralize.documentWord(23), "документа")
        XCTAssertEqual(DirectoryPluralize.documentWord(101), "документ")
    }

    func testParticipantWord() {
        XCTAssertEqual(DirectoryPluralize.participantWord(1), "участник")
        XCTAssertEqual(DirectoryPluralize.participantWord(3), "участника")
        XCTAssertEqual(DirectoryPluralize.participantWord(11), "участников")
        XCTAssertEqual(DirectoryPluralize.participantWord(25), "участников")
        XCTAssertEqual(DirectoryPluralize.participantWord(32), "участника")
    }

    func testDayWord() {
        XCTAssertEqual(DirectoryPluralize.dayWord(1), "день")
        XCTAssertEqual(DirectoryPluralize.dayWord(2), "дня")
        XCTAssertEqual(DirectoryPluralize.dayWord(4), "дня")
        XCTAssertEqual(DirectoryPluralize.dayWord(5), "дней")
        XCTAssertEqual(DirectoryPluralize.dayWord(11), "дней")
        XCTAssertEqual(DirectoryPluralize.dayWord(13), "дней")
        XCTAssertEqual(DirectoryPluralize.dayWord(21), "день")
        XCTAssertEqual(DirectoryPluralize.dayWord(22), "дня")
        XCTAssertEqual(DirectoryPluralize.dayWord(111), "дней")
        XCTAssertEqual(DirectoryPluralize.dayWord(101), "день")
    }

    func testWordGenericMatchesSpecific() {
        for n in [0, 1, 2, 3, 4, 5, 10, 11, 12, 13, 14, 15, 20, 21, 22, 24, 25, 100, 101, 111, 112, 121] {
            XCTAssertEqual(DirectoryPluralize.word(n, one: "день", two: "дня", five: "дней"),
                           DirectoryPluralize.dayWord(n))
        }
    }

    func testFormatDaysLeftИспользуетОбщееСклонение() {
        let today = DirectoryDate.todayStringMoscow()
        XCTAssertEqual(DirectoryDate.formatDaysLeft(today), "сегодня")
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.addDays(today, 2)), "осталось 2 дня")
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.addDays(today, 5)), "осталось 5 дней")
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.addDays(today, 11)), "осталось 11 дней")
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.addDays(today, 21)), "осталось 21 день")
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.addDays(today, -3)), "просрочено на 3 дня")
    }
}
