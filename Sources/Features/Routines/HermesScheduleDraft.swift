import Foundation

// Расписание рутины Гермеса в виде, который собирается «барабанами», а не
// руками набранной строкой.
//
// Гермес понимает две формы: интервал («30m», «every 2h») и cron из пяти
// полей («0 8 * * 1-5»). Здесь выбор пользователя переводится ровно в них,
// и обратно — чтобы форма открывалась с тем, что уже стоит в рутине.
//
// Чистая логика без SwiftUI: проверяется стендом
// `Tools/hermes_schedule_stand.swift` (без симулятора).
public struct HermesScheduleDraft: Equatable {
    public enum Mode: String, CaseIterable, Hashable {
        case minutes
        case hours
        case daily
        case weekdays
        case days
        /// Расписание, которое барабанами не описать: `*/15`, день месяца.
        case custom

        public var title: String {
            switch self {
            case .minutes: return "Каждые N минут"
            case .hours: return "Каждые N часов"
            case .daily: return "Каждый день"
            case .weekdays: return "По будням"
            case .days: return "По дням недели"
            case .custom: return "Как есть (cron)"
            }
        }
    }

    public var mode: Mode
    /// Для интервала: сколько минут или часов.
    public var amount: Int
    public var hour: Int
    public var minute: Int
    /// Дни недели в cron-нумерации: 0 — воскресенье, 1 — понедельник.
    public var days: Set<Int>
    /// Исходная строка для режима «как есть».
    public var raw: String

    public static let weekdayOrder = [1, 2, 3, 4, 5, 6, 0]
    public static let weekdayTitles = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]

    public init(schedule: String) {
        mode = .daily
        amount = 30
        hour = 9
        minute = 0
        days = [1, 3, 5]
        raw = schedule
        parse(schedule)
    }

    private mutating func parse(_ schedule: String) {
        let value = schedule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            mode = .custom
            return
        }

        // Интервал: «30m», «2h», «every 30m».
        var interval = value.lowercased()
        if interval.hasPrefix("every ") { interval = String(interval.dropFirst(6)) }
        if let unit = interval.last, unit == "m" || unit == "h",
           let number = Int(interval.dropLast()), number > 0 {
            amount = number
            mode = unit == "m" ? .minutes : .hours
            return
        }

        // Cron из пяти полей: понимаем только звёздочку в дне месяца.
        let parts = value.split(separator: " ").map(String.init)
        guard parts.count == 5, parts[2] == "*", parts[3] == "*",
              let minuteValue = Int(parts[0]), (0...59).contains(minuteValue),
              let hourValue = Int(parts[1]), (0...23).contains(hourValue) else {
            mode = .custom
            return
        }
        minute = minuteValue
        hour = hourValue
        let dayOfWeek = parts[4]
        if dayOfWeek == "*" {
            mode = .daily
        } else if dayOfWeek == "1-5" {
            mode = .weekdays
        } else {
            var parsed: Set<Int> = []
            for chunk in dayOfWeek.split(separator: ",") {
                let pieces = chunk.split(separator: "-").map(String.init)
                // В cron 7 — тоже воскресенье, поэтому допускаем 0…7 и нормализуем.
                guard let start = Int(pieces[0]), let end = pieces.count > 1 ? Int(pieces[1]) : start,
                      (0...7).contains(start), (0...7).contains(end), start <= end else {
                    mode = .custom
                    return
                }
                for day in start...end { parsed.insert(day % 7) }
            }
            guard !parsed.isEmpty else {
                mode = .custom
                return
            }
            days = parsed
            mode = .days
        }
    }

    /// Строка для Гермеса — ровно та форма, которую он принимает.
    public var schedule: String {
        switch mode {
        case .minutes: return "\(amount)m"
        case .hours: return "\(amount)h"
        case .daily: return "\(minute) \(hour) * * *"
        case .weekdays: return "\(minute) \(hour) * * 1-5"
        case .days:
            let sorted = days.sorted()
            guard !sorted.isEmpty else { return "\(minute) \(hour) * * *" }
            return "\(minute) \(hour) * * \(sorted.map(String.init).joined(separator: ","))"
        case .custom: return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Можно ли сохранять: «как есть» требует непустую строку.
    public var isValid: Bool {
        switch mode {
        case .custom: return !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .days: return !days.isEmpty
        default: return amount > 0
        }
    }
}
