import Foundation

// Тексты дат для экранов задачи — spec/SCREENS-1.md §4.1 (`lib/date.ts`).
//
// MAK-200: массивы месяцев и правила склонений больше не дублируются —
// тело берётся из `DirectoryDate` и `DirectoryPluralize`. Публичные имена
// этого типа (`dueLabel`, `daysLeft`, `absoluteTime`, `relativeTime`,
// `timeRange`, `moscow`) сохранены: их зовут экраны задач.
enum TaskDateText {

    static var moscow: TimeZone { DirectoryDate.moscow }

    /// Календарь МСК создаётся один раз: `Calendar(identifier:)` — не дешёвая
    /// операция, а `moscowCalendar()` звался на каждый вызов подписи времени.
    private static let moscowCal: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = moscow
        return cal
    }()

    private static func moscowCalendar() -> Calendar { moscowCal }

    /// Разница в календарных днях между двумя датами по московскому времени.
    private static func dayDiff(_ date: Date, from reference: Date) -> Int {
        let cal = moscowCalendar()
        let a = cal.startOfDay(for: reference)
        let b = cal.startOfDay(for: date)
        return cal.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// `formatDueLabel` — «Срок»-подпись.
    static func dueLabel(_ date: Date, now: Date = Date()) -> String {
        let cal = moscowCalendar()
        let comps = cal.dateComponents([.day, .month, .year], from: date)
        return DirectoryDate.dueLabelText(
            day: comps.day ?? 1,
            month: comps.month ?? 1,
            year: comps.year ?? cal.component(.year, from: now),
            daysFromToday: dayDiff(date, from: now),
            currentYear: cal.component(.year, from: now)
        )
    }

    /// `formatDaysLeft` — короткая подпись «сколько осталось».
    static func daysLeft(_ date: Date, now: Date = Date()) -> String {
        let diff = dayDiff(date, from: now)
        switch diff {
        case 0: return "сегодня"
        case 1: return "завтра"
        case -1: return "вчера"
        case let d where d > 0: return "осталось \(d) \(DirectoryPluralize.dayWord(d))"
        default: return "просрочено на \(-diff) \(DirectoryPluralize.dayWord(-diff))"
        }
    }

    /// `formatTimeRange` — «13:45» без длительности, «13:45—14:30» с ней.
    /// Переход через полночь заворачивает конец на следующие сутки без второй даты.
    static func timeRange(start: String, durationMin: Int?) -> String {
        guard let durationMin, durationMin > 0,
              let (h, m) = DateFormats.localTimeComponents(start) else { return start }
        let totalStart = h * 60 + m
        let totalEnd = (totalStart + durationMin) % (24 * 60)
        let endH = totalEnd / 60, endM = totalEnd % 60
        return "\(start)—\(String(format: "%02d:%02d", endH, endM))"
    }

    /// `formatRelativeTime` — для комментариев/журнала.
    static func relativeTime(_ date: Date, now: Date = Date()) -> String {
        DirectoryDate.relative(date, now: now)
    }

    /// `formatAbsoluteTime` — абсолютное время рядом с относительным.
    /// Сегодня — только «18:28»; в другой день — «31 авг, 18:28» (год не пишется).
    static func absoluteTime(_ date: Date, now: Date = Date()) -> String {
        let cal = moscowCalendar()
        let hm = String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
        if dayDiff(date, from: now) == 0 { return hm }
        let comps = cal.dateComponents([.day, .month], from: date)
        let month = DirectoryDate.monthsShort[max(0, min(11, (comps.month ?? 1) - 1))]
        return "\(comps.day ?? 1) \(month), \(hm)"
    }

    /// Буквы дней недели для мини-календаря — неделя с понедельника (spec §3.6).
    static let weekdayLetters = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    /// День срока форматируется в зоне задачи через общий TaskDay.
    static func calendarDateStringMoscow(_ date: Date) -> String {
        TaskDay.string(from: date)
    }
}
