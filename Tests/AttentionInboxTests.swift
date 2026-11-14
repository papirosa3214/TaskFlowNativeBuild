import XCTest

/// Правила «Входящих»: потолок вопроса, новые/нажатые и подпись времени.
/// Чистая логика — проверяется на хосте (`Tools/test_attention_inbox.py`).
final class AttentionInboxTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }()

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: string)!
    }

    // Час — потолок только для вопроса (владелец 15.11.2026).
    func testQuestionExpiresAfterHour() {
        let now = date("2026-11-15 12:00")
        XCTAssertFalse(AttentionInboxPolicy.isExpired(kind: "question", createdAt: date("2026-11-15 11:01"), now: now))
        XCTAssertTrue(AttentionInboxPolicy.isExpired(kind: "question", createdAt: date("2026-11-15 11:00"), now: now))
        XCTAssertTrue(AttentionInboxPolicy.isExpired(kind: "question", createdAt: date("2026-11-15 09:30"), now: now))
    }

    // Согласование и блокировка живут, пока задача ждёт владельца: у них свой срок.
    func testApprovalAndDecisionDoNotExpire() {
        let now = date("2026-11-15 12:00")
        XCTAssertFalse(AttentionInboxPolicy.isExpired(kind: "approval", createdAt: date("2026-11-13 09:00"), now: now))
        XCTAssertFalse(AttentionInboxPolicy.isExpired(kind: "decision", createdAt: date("2026-11-13 09:00"), now: now))
    }

    // Вопрос без даты не истекает: иначе разбор сломанного поля молча съедал бы его.
    func testQuestionWithoutDateStays() {
        XCTAssertFalse(AttentionInboxPolicy.isExpired(kind: "question", createdAt: nil, now: date("2026-11-15 12:00")))
    }

    func testUnreadCountCountsUnseen() {
        let tickets = [ticket("question:a"), ticket("question:b"), ticket("question:c")]
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(tickets, seen: []), 3)
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(tickets, seen: ["question:b"]), 2)
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(tickets, seen: ["question:a", "question:b", "question:c"]), 0)
    }

    func testIsNewUntilPressed() {
        XCTAssertTrue(AttentionInboxPolicy.isNew("question:a", seen: []))
        XCTAssertFalse(AttentionInboxPolicy.isNew("question:a", seen: ["question:a"]))
    }

    // Подпись как в почте: сегодня — часы, вчера — «вчера», дальше — день и месяц.
    func testDateLineToday() {
        XCTAssertEqual(AttentionInboxPolicy.dateLine(createdAt: date("2026-11-15 09:07"), now: date("2026-11-15 12:00"), calendar: calendar),
                       "09:07")
    }

    func testDateLineYesterday() {
        XCTAssertEqual(AttentionInboxPolicy.dateLine(createdAt: date("2026-11-14 22:41"), now: date("2026-11-15 12:00"), calendar: calendar),
                       "вчера, 22:41")
    }

    func testDateLineThisYear() {
        XCTAssertEqual(AttentionInboxPolicy.dateLine(createdAt: date("2026-11-12 08:00"), now: date("2026-11-15 12:00"), calendar: calendar),
                       "12 нояб.")
    }

    func testDateLineOlderYear() {
        XCTAssertEqual(AttentionInboxPolicy.dateLine(createdAt: date("2025-12-31 23:10"), now: date("2026-11-15 12:00"), calendar: calendar),
                       "31 дек. 2025")
    }

    private func ticket(_ id: String) -> ApiAttentionTicket {
        // Разбор настоящего ответа сервера: модель не должна «придумывать» поля.
        let json = """
        {"id":"\(id)","kind":"question","title":"Вопрос","body":"","role":"QA","role_id":"role_qa",
         "task_id":null,"chat_id":null,"context_title":null,"project":null,
         "created_at":"2026-11-15T08:00:00Z","question":null}
        """
        return try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(json.utf8))
    }
}
