import Foundation

// Единый слой дат и русских подписей для «Справочников», «Планирования»,
// карточек задач, проектов, ролей и уведомлений.
//
// MAK-200: до этой правки одно и то же жило четырьмя копиями — здесь, в
// `TodayDate` (Features/Planner/PlannerDate.swift), в `UpcomingDate`
// (PlannerRangeDate.swift) и в `TaskDateText` (Tasks/Support): массивы
// месяцев, разбор «сегодня/завтра», формула «осталось N дней» и склонения.
// Копии успели разъехаться. Теперь реализация одна — этот файл и
// `DirectoryPluralize`; экранные типы остались фасадами со своими
// публичными именами и берут тело отсюда.
//
// ⚠️ Группировка «Сегодня/Вчера» на экране Активности — ЕДИНСТВЕННОЕ место
// в этом файле, где день считается по таймзоне УСТРОЙСТВА, а не Москвы:
// сверено с живым `src/screens/ActivityScreen.tsx` (`dayKey` берёт
// `d.getFullYear()/getMonth()/getDate()` — локальные геттеры JS Date, то
// есть таймзона браузера/устройства). Уведомления и «срок» задачи, наоборот,
// парсятся в UTC/календарной дате — см. функции ниже, у каждой свой комментарий.
enum DirectoryDate {

    // MARK: - Таймзона и календарная арифметика

    static var moscow: TimeZone { TimeZone(identifier: "Europe/Moscow") ?? .current }

    /// «Сегодня» строго по МСК (spec §4.1) — независимо от таймзоны устройства.
    static func todayStringMoscow() -> String {
        CalendarDateMath.dateString(Date(), timeZone: moscow)
    }

    /// `YYYY-MM-DD` → полночь UTC: чистая календарная метка, без сдвига по
    /// зоне устройства.
    static func calendarDate(_ raw: String?) -> Date? {
        CalendarDateMath.calendarDate(raw)
    }

    static func calendarDateString(_ date: Date) -> String {
        CalendarDateMath.calendarDateString(date)
    }

    /// `YYYY-MM-DD` + N дней; невалидная строка возвращается как есть.
    static func addDays(_ dateStr: String, _ days: Int) -> String {
        CalendarDateMath.addingDays(dateStr, days) ?? dateStr
    }

    // MARK: - Месяцы и дни недели

    static let monthsShort = ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
    static let monthsGenitiveFull = [
        "января", "февраля", "марта", "апреля", "мая", "июня",
        "июля", "августа", "сентября", "октября", "ноября", "декабря",
    ]
    /// Воскресенье первым — индексы `CalendarDateMath.weekdayIndex` (0 = вс).
    static let weekdaysFull = ["Воскресенье", "Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота"]
    static let weekdaysShort = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]

    // MARK: - «31 авг» — короткая дата срока задачи (LabelTasksScreen/ProjectTasksScreen)

    /// `due_date` — календарная дата без времени, парсится в UTC (та же
    /// логика, что `Core/Common/DateFormats.calendarDate`) — чисто метка
    /// дня, не момент времени.
    static func dueShort(_ dueDate: String) -> String {
        guard let comps = CalendarDateMath.components(dueDate) else { return dueDate }
        return "\(comps.day) \(monthsShort[comps.month - 1])"
    }

    /// «31 авг» — обычный бейдж срока строки задачи (`formatDue` в `TaskRow.tsx`).
    static func formatDuePlain(_ dueDate: String) -> String {
        dueShort(dueDate)
    }

    /// 0 — сегодня, 1 — завтра, отрицательное — просрочено (МСК).
    static func daysUntil(_ dueDate: String) -> Int {
        guard let target = calendarDate(dueDate), let base = calendarDate(todayStringMoscow()) else { return 0 }
        let seconds = target.timeIntervalSince(base)
        return Int((seconds / 86_400).rounded())
    }

    /// «осталось 3 дня» / «сегодня» / «завтра» / «вчера» / «просрочено на N дней».
    static func formatDaysLeft(_ dueDate: String) -> String {
        let d = daysUntil(dueDate)
        if d == 0 { return "сегодня" }
        if d == 1 { return "завтра" }
        if d == -1 { return "вчера" }
        let n = abs(d)
        let word = DirectoryPluralize.dayWord(n)
        return d > 0 ? "осталось \(n) \(word)" : "просрочено на \(n) \(word)"
    }

    // MARK: - «Срок»-подпись: «Сегодня, 31 авг.» / «Завтра, 1 сен.» / «31 авг.»

    /// Общая сборка подписи срока. `daysFromToday` — разница календарных
    /// дней по МСК; год пишется только когда он не текущий.
    static func dueLabelText(day: Int, month: Int, year: Int, daysFromToday: Int, currentYear: Int) -> String {
        let monthName = monthsShort[max(0, min(11, month - 1))]
        if daysFromToday == 0 { return "Сегодня, \(day) \(monthName)." }
        if daysFromToday == 1 { return "Завтра, \(day) \(monthName)." }
        if year != currentYear { return "\(day) \(monthName) \(year)" }
        return "\(day) \(monthName)."
    }

    /// «Сегодня, 31 авг.» / «Завтра, 1 сен.» / «31 авг.» / «31 авг 2027» (другой год).
    static func formatDueLabel(_ dateStr: String) -> String {
        guard let comps = CalendarDateMath.components(dateStr) else { return dateStr }
        let currentYear = CalendarDateMath.components(todayStringMoscow())?.year ?? 1970
        return dueLabelText(
            day: comps.day,
            month: comps.month,
            year: comps.year,
            daysFromToday: daysUntil(dateStr),
            currentYear: currentYear
        )
    }

    // MARK: - День недели и дата

    private static func dayMonth(_ dateStr: String) -> (day: Int, month: String, year: Int, weekday: Int)? {
        guard let comps = CalendarDateMath.components(dateStr),
              let weekday = CalendarDateMath.weekdayIndex(dateStr) else { return nil }
        // CalendarDateMath.weekdayIndex: 0 = воскресенье … 6 = суббота,
        // совпадает с индексом `weekdaysFull`.
        return (comps.day, monthsShort[comps.month - 1], comps.year, weekday)
    }

    /// «Вторник 1» — старый формат крупного заголовка.
    static func formatWeekdayDateLabel(_ dateStr: String) -> String {
        guard let (day, _, _, weekday) = dayMonth(dateStr) else { return dateStr }
        return "\(weekdaysFull[weekday]) \(day)"
    }

    /// «Вторник» — крупный заголовок «Сегодня».
    static func formatWeekdayLabel(_ dateStr: String) -> String {
        guard let (_, _, _, weekday) = dayMonth(dateStr) else { return dateStr }
        return weekdaysFull[weekday]
    }

    /// «1 сентября» — компактная дата в схлопнутой шапке: месяц целиком.
    static func formatDayMonthFull(_ dateStr: String) -> String {
        guard let (day, _, _, _) = dayMonth(dateStr), let d = calendarDate(dateStr) else { return dateStr }
        // Месяц считаем по МСК: метка — полночь UTC, в МСК это 03:00 того же
        // дня, но месяц берём из самой московской даты.
        let moscowDay = CalendarDateMath.dateString(d, timeZone: moscow)
        let parts = moscowDay.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]) else { return dateStr }
        return "\(day) \(monthsGenitiveFull[month - 1])"
    }

    /// «31 авг. · Понедельник» — заголовок колонки «Сегодня» на доске.
    static func formatColumnDateLabel(_ dateStr: String) -> String {
        guard let (day, month, _, weekday) = dayMonth(dateStr) else { return dateStr }
        return "\(day) \(month). · \(weekdaysFull[weekday])"
    }

    /// «Чт 31» — подпись колонки дня в виде «часы».
    static func formatDayColumnLabel(_ dateStr: String) -> String {
        guard let (day, _, _, weekday) = dayMonth(dateStr) else { return dateStr }
        return "\(weekdaysShort[weekday]) \(day)"
    }

    // MARK: - Уведомления: «вчера · 30 авг, 11:41» — относительное + абсолютное,
    // московское время (спека `lib/date.ts` §4.1; `created_at` парсится через
    // `DateFormats.sqliteUTC`).

    static func relative(_ date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "только что" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes) мин. назад" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) ч. назад" }
        let days = hours / 24
        if days == 1 { return "вчера" }
        return "\(days) дн. назад"
    }

    static func absolute(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = moscow
        let comps = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        let hm = String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        let month = monthsShort[max(0, min(11, (comps.month ?? 1) - 1))]
        return "\(comps.day ?? 1) \(month), \(hm)"
    }

    // MARK: - Активность: группировка выполненных задач по дню — ЛОКАЛЬНАЯ
    // таймзона устройства (см. предупреждение в шапке файла).

    /// `YYYY-MM-DD` по календарю УСТРОЙСТВА — ключ группы.
    static func dayKeyLocal(_ date: Date) -> String {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 1970, comps.month ?? 1, comps.day ?? 1)
    }

    static func todayKeyLocal() -> String { dayKeyLocal(Date()) }

    static func addDaysLocal(_ key: String, _ days: Int) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return key }
        var calendar = Calendar.current
        calendar.timeZone = .current
        var comps = DateComponents()
        comps.year = parts[0]; comps.month = parts[1]; comps.day = parts[2]
        guard let base = calendar.date(from: comps),
              let shifted = calendar.date(byAdding: .day, value: days, to: base) else { return key }
        return dayKeyLocal(shifted)
    }

    /// «Сегодня» / «Вчера» / «31 августа» — заголовок группы CompletedTaskCard.
    static func groupLabel(_ key: String, today: String, yesterday: String) -> String {
        if key == today { return "Сегодня" }
        if key == yesterday { return "Вчера" }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, parts[1] >= 1, parts[1] <= 12 else { return key }
        return "\(parts[2]) \(monthsGenitiveFull[parts[1] - 1])"
    }

    /// «18:28» — время выполнения на карточке (локальное устройство, как в вебе).
    static func timeLocal(_ date: Date) -> String {
        let calendar = Calendar.current
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }
}
