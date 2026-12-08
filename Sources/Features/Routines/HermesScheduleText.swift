import Foundation

// Подпись расписания рутины Гермеса.
//
// Гермес хранит расписание либо интервалом («15m», «every 2h»), либо
// cron-выражением. Правило не досчитывается: понятные формы переводятся
// по-русски, остальное показывается как есть — врать про «каждый вторник»
// там, где клиент не уверен, хуже, чем показать исходную строку.
public enum HermesScheduleText {
    private static let weekdays = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]

    public static func describe(_ routine: ApiHermesRoutine) -> String {
        let raw = routine.scheduleDisplay.isEmpty ? routine.schedule : routine.scheduleDisplay
        return describe(raw)
    }

    public static func describe(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return "—" }
        if let interval = intervalLabel(value) { return interval }
        if let cron = cronLabel(value) { return cron }
        return value
    }

    /// «15m» / «every 15m» / «2h» → «каждые 15 мин».
    private static func intervalLabel(_ value: String) -> String? {
        var body = value.lowercased()
        if body.hasPrefix("every ") { body = String(body.dropFirst(6)) }
        let units: [(String, String)] = [("m", "мин"), ("h", "ч"), ("d", "дн")]
        for (suffix, noun) in units where body.hasSuffix(suffix) {
            let digits = String(body.dropLast(suffix.count))
            guard let number = Int(digits), number > 0 else { return nil }
            return "каждые \(number) \(noun)"
        }
        return nil
    }

    /// «0 8 * * 1-5» → «Пн–Пт 08:00»; «0 9 * * *» → «ежедневно 09:00».
    private static func cronLabel(_ value: String) -> String? {
        let parts = value.split(separator: " ").map(String.init)
        guard parts.count == 5,
              parts[2] == "*", parts[3] == "*",
              let minute = Int(parts[0]), (0...59).contains(minute),
              let hour = Int(parts[1]), (0...23).contains(hour) else { return nil }
        let time = String(format: "%02d:%02d", hour, minute)
        let dayOfWeek = parts[4]
        if dayOfWeek == "*" { return "ежедневно \(time)" }
        if dayOfWeek == "1-5" { return "Пн–Пт \(time)" }
        if let day = Int(dayOfWeek), (0...6).contains(day) { return "\(weekdays[day]) \(time)" }
        return nil
    }
}
