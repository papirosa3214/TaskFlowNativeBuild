import Foundation

/// Ready server day buckets; the client only validates and formats the API response.
struct OverviewChatActivity: Decodable {
    struct Day: Decodable {
        let day: String
        let requests: Int
        let replies: Int
        let chats: Int
    }
    struct DisplayDay {
        let date: Date
        let requests: Int
        let replies: Int
        let chats: Int
    }
    let time_zone: String
    let history_start: String?
    let days: [Day]

    enum InvalidResponse: Error { case grid }

    func displayDays() throws -> [DisplayDay] {
        guard days.count == 182, let timeZone = TimeZone(identifier: time_zone) else {
            throw InvalidResponse.grid
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        var previous: Date?
        return try days.map { entry in
            guard entry.requests >= 0, entry.replies >= 0, entry.chats >= 0,
                  let date = formatter.date(from: entry.day), formatter.string(from: date) == entry.day else {
                throw InvalidResponse.grid
            }
            if let previous {
                guard calendar.date(byAdding: .day, value: 1, to: previous) == date else {
                    throw InvalidResponse.grid
                }
            } else if calendar.component(.weekday, from: date) != 2 {
                throw InvalidResponse.grid
            }
            previous = date
            return DisplayDay(date: date, requests: entry.requests, replies: entry.replies, chats: entry.chats)
        }
    }
}
