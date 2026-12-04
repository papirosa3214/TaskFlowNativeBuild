import XCTest
@testable import TaskFlow

final class OverviewActivityTests: XCTestCase {
    private func payload() -> OverviewChatActivity {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let start = formatter.date(from: "2026-06-08")!
        return OverviewChatActivity(time_zone: "Europe/Moscow", history_start: "2026-11-26", days: (0..<182).map { offset in
            .init(day: formatter.string(from: calendar.date(byAdding: .day, value: offset, to: start)!), requests: offset == 178 ? 170 : 0, replies: offset == 178 ? 80 : 0, chats: offset == 178 ? 5 : 0)
        })
    }
    func testProjectsServerCountsWithoutRegroupingAndUsesResponseTimezone() throws {
        let result = try payload().displayDays()
        XCTAssertEqual(result.count, 182)
        guard result.count == 182 else { return }
        XCTAssertEqual(result[178].requests, 170)
        XCTAssertEqual(result[178].replies, 80)
        XCTAssertEqual(result[178].chats, 5)
        XCTAssertEqual(ISO8601DateFormatter().string(from: result[0].date), "2026-06-07T21:00:00Z")
    }
    func testRejectsIncompleteDuplicateAndUnorderedGrids() {
        let p = payload()
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: p.time_zone, history_start: nil, days: Array(p.days.dropLast())).displayDays())
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: p.time_zone, history_start: nil, days: Array(repeating: p.days[0], count: 182)).displayDays())
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: p.time_zone, history_start: nil, days: p.days.reversed()).displayDays())
    }
    func testRejectsInvalidDateTimezoneAndNegativeCounts() {
        let p = payload()
        var entries = p.days
        entries[0] = .init(day: "2026-02-31", requests: 1, replies: 0, chats: 0)
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: p.time_zone, history_start: nil, days: entries).displayDays())
        entries = p.days
        entries[0] = .init(day: entries[0].day, requests: -1, replies: 0, chats: 0)
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: p.time_zone, history_start: nil, days: entries).displayDays())
        XCTAssertThrowsError(try OverviewChatActivity(time_zone: "Bad/Zone", history_start: nil, days: p.days).displayDays())
    }
}
