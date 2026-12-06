import XCTest
@testable import TaskFlow

/// Юнит-тесты на общий слой дат `DirectoryDate` (MAK-200: сюда переехали
/// форматирование и арифметика из удалённого `TodayDate`) — чистые функции,
/// без сети и UI.
/// Без сети, без UI, без мока Moscow-таймзоны в часах (завязано на Date()).
final class DirectoryDateTests: XCTestCase {

    // MARK: addDays — границы месяца/года

    func testAddDaysВнутриМесяца() {
        XCTAssertEqual(DirectoryDate.addDays("2026-09-15", 5), "2026-09-20")
    }

    func testAddDaysЧерезГраницуМесяца() {
        // 28 февраля + 3 дня → 3 марта
        XCTAssertEqual(DirectoryDate.addDays("2026-02-28", 3), "2026-03-03")
    }

    func testAddDaysВисокосныйГод() {
        // 2028 — високосный; 29 февраля + 1 день
        XCTAssertEqual(DirectoryDate.addDays("2028-02-29", 1), "2028-03-01")
    }

    func testAddDaysЧерезГраницуГода() {
        XCTAssertEqual(DirectoryDate.addDays("2026-12-31", 1), "2027-01-01")
    }

    func testAddDaysОтрицательное() {
        XCTAssertEqual(DirectoryDate.addDays("2026-09-15", -5), "2026-09-10")
    }

    func testAddDaysНевалиднаяДатаВозвращаетИсходную() {
        XCTAssertEqual(DirectoryDate.addDays("not-a-date", 3), "not-a-date")
    }

    // MARK: daysUntil — относительные сутки

    func testDaysUntilСегодня() {
        let today = DirectoryDate.todayStringMoscow()
        XCTAssertEqual(DirectoryDate.daysUntil(today), 0)
    }

    func testDaysUntilЗавтра() {
        let tomorrow = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 1)
        XCTAssertEqual(DirectoryDate.daysUntil(tomorrow), 1)
    }

    func testDaysUntilВчера() {
        let yesterday = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), -1)
        XCTAssertEqual(DirectoryDate.daysUntil(yesterday), -1)
    }

    func testDaysUntilНеделяВперёд() {
        let week = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 7)
        XCTAssertEqual(DirectoryDate.daysUntil(week), 7)
    }

    func testDaysUntilНевалиднаяДата() {
        XCTAssertEqual(DirectoryDate.daysUntil("not-a-date"), 0)
    }

    // MARK: formatDaysLeft — склонения и спецслучаи

    func testFormatDaysLeftСегодня() {
        XCTAssertEqual(DirectoryDate.formatDaysLeft(DirectoryDate.todayStringMoscow()), "сегодня")
    }

    func testFormatDaysLeftЗавтра() {
        let tomorrow = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 1)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(tomorrow), "завтра")
    }

    func testFormatDaysLeftВчера() {
        let yesterday = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), -1)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(yesterday), "вчера")
    }

    func testFormatDaysLeft1День() {
        let d = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 2)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(d), "осталось 2 дня")
    }

    func testFormatDaysLeft5Дней() {
        let d = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 5)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(d), "осталось 5 дней")
    }

    func testFormatDaysLeft11Дней() {
        // 11..14 — особое исключение в русском склонении: «дней», не «дней» (но 11 попадает в исключение)
        let d = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 11)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(d), "осталось 11 дней")
    }

    func testFormatDaysLeft21День() {
        // 21 — снова «день» (1, 21, 31…)
        let d = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 21)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(d), "осталось 21 день")
    }

    func testFormatDaysLeftПросрочено() {
        let d = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), -3)
        XCTAssertEqual(DirectoryDate.formatDaysLeft(d), "просрочено на 3 дня")
    }

    // MARK: formatDueLabel — относительные подписи

    func testFormatDueLabelСегодня() {
        XCTAssertTrue(DirectoryDate.formatDueLabel(DirectoryDate.todayStringMoscow()).hasPrefix("Сегодня,"))
    }

    func testFormatDueLabelЗавтра() {
        let tomorrow = DirectoryDate.addDays(DirectoryDate.todayStringMoscow(), 1)
        XCTAssertTrue(DirectoryDate.formatDueLabel(tomorrow).hasPrefix("Завтра,"))
    }

    func testFormatDueLabelДругойГод() {
        // 2030 — заведомо другой год от текущего
        XCTAssertTrue(DirectoryDate.formatDueLabel("2030-03-15").contains("2030"))
    }

    func testFormatDueLabelНевалиднаяВозвращаетИсходную() {
        XCTAssertEqual(DirectoryDate.formatDueLabel("xxx"), "xxx")
    }

    // MARK: formatWeekdayDateLabel — день недели + дата

    func testFormatWeekdayDateLabelСодержитДеньНедедели() {
        let result = DirectoryDate.formatWeekdayDateLabel("2026-09-01")  // известно: вторник
        XCTAssertTrue(result.contains("Вторник"), "Ожидали «Вторник» в \(result)")
    }

    func testFormatWeekdayDateLabelНевалиднаяВозвращаетИсходную() {
        XCTAssertEqual(DirectoryDate.formatWeekdayDateLabel("xxx"), "xxx")
    }

    // MARK: formatWeekdayLabel — только день недели для большой шапки

    func testFormatWeekdayLabelВозвращаетТолькоДеньНедели() {
        XCTAssertEqual(DirectoryDate.formatWeekdayLabel("2026-09-01"), "Вторник")
    }

    func testFormatWeekdayLabelНевалиднаяВозвращаетИсходную() {
        XCTAssertEqual(DirectoryDate.formatWeekdayLabel("xxx"), "xxx")
    }

    // MARK: calendarDate / calendarDateString — round-trip

    func testCalendarDateRoundTrip() {
        XCTAssertEqual(DirectoryDate.calendarDateString(DirectoryDate.calendarDate("2026-09-15")!), "2026-09-15")
    }

    func testCalendarDateEmptyВозвращаетNil() {
        XCTAssertNil(DirectoryDate.calendarDate(""))
        XCTAssertNil(DirectoryDate.calendarDate(nil))
    }

    // MARK: formatColumnDateLabel / formatDuePlain / formatDayColumnLabel

    func testFormatColumnDateLabelСодержитДеньНедедели() {
        let result = DirectoryDate.formatColumnDateLabel("2026-09-01")
        XCTAssertTrue(result.contains("Вторник"))
    }

    func testFormatDuePlain() {
        XCTAssertEqual(DirectoryDate.formatDuePlain("2026-09-15"), "15 сен")
    }

    func testFormatDayColumnLabel() {
        XCTAssertEqual(DirectoryDate.formatDayColumnLabel("2026-09-01"), "Вт 1")
    }

    // MARK: - DirectoryDate: короткая дата, группы активности

    func testDueShortИFormatDuePlain() {
        XCTAssertEqual(DirectoryDate.dueShort("2026-09-15"), "15 сен")
        XCTAssertEqual(DirectoryDate.formatDuePlain("2026-09-15"), "15 сен")
        XCTAssertEqual(DirectoryDate.formatDuePlain("not-a-date"), "not-a-date")
    }

    func testGroupLabel() {
        XCTAssertEqual(DirectoryDate.groupLabel("2026-08-31", today: "2026-08-31", yesterday: "2026-08-30"), "Сегодня")
        XCTAssertEqual(DirectoryDate.groupLabel("2026-08-30", today: "2026-08-31", yesterday: "2026-08-30"), "Вчера")
        XCTAssertEqual(DirectoryDate.groupLabel("2026-08-31", today: "2026-09-05", yesterday: "2026-09-04"), "31 августа")
        XCTAssertEqual(DirectoryDate.groupLabel("мусор", today: "2026-09-05", yesterday: "2026-09-04"), "мусор")
    }

    func testAddDaysLocal() {
        XCTAssertEqual(DirectoryDate.addDaysLocal("2026-01-31", 1), "2026-02-01")
        XCTAssertEqual(DirectoryDate.addDaysLocal("2026-03-01", -1), "2026-02-28")
        XCTAssertEqual(DirectoryDate.addDaysLocal("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(DirectoryDate.addDaysLocal("мусор", 1), "мусор")
    }

    func testDueShortСклонениеМесяца() {
        XCTAssertEqual(DirectoryDate.dueShort("2026-01-01"), "1 янв")
        XCTAssertEqual(DirectoryDate.dueShort("2026-05-09"), "9 мая")
        XCTAssertEqual(DirectoryDate.dueShort("2026-12-31"), "31 дек")
    }
}
