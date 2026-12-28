import XCTest

/// Правила «Входящих»: потолок вопроса, новые/нажатые и подпись времени.
/// Чистая логика — проверяется на хосте (`Tools/test_attention_inbox.py`).
final class AttentionInboxTests: XCTestCase {
    func testPlannotatorInboxLinkDoesNotDependOnPendingLetters() throws {
        func feed(_ url: String?) throws -> ApiAttention {
            var json: [String: Any] = ["ok": true, "groups": [], "tickets": []]
            if let url { json["plannotator_url"] = url }
            return try JSONDecoder().decode(ApiAttention.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let base = "https://review.private.example:45703/editor/"
        XCTAssertEqual(try feed(base + "#thread=old").plannotatorURL, URL(string: base))
        XCTAssertNil(try feed(nil).plannotatorURL)
        XCTAssertNil(try feed("javascript:alert(1)").plannotatorURL)
        XCTAssertNil(try feed("https://user:pass@review.private.example/").plannotatorURL)
    }

    func testPlannotatorOldServerUsesOriginalLetterBase() throws {
        let json: [String: Any] = ["ok": true, "groups": [], "tickets": [
            ["id": "plannotator:msg_example", "kind": "thread",
             "link": "https://review.private.example/editor/#project=p&thread=msg_example"]
        ]]
        let feed = try JSONDecoder().decode(ApiAttention.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(feed.plannotatorURL, URL(string: "https://review.private.example/editor/"))
    }

    func testPlannotatorLetterRetainsExactOriginalURLOnlyForValidIDs() throws {
        func action(id: String, kind: String = "thread", link: String = "https://review.private.example/#thread=msg_example") throws -> AttentionTicketAction? {
            let bytes = try JSONSerialization.data(withJSONObject: ["id": id, "kind": kind, "link": link])
            return try JSONDecoder().decode(ApiAttentionTicket.self, from: bytes).action
        }
        let link = URL(string: "https://review.private.example/#thread=msg_example")!
        XCTAssertEqual(try action(id: "plannotator:msg_example"), .plannotator(.init(id: "msg_example", originalURL: link)))
        XCTAssertEqual(try action(id: "someone-else"), .link(link))
        XCTAssertEqual(try action(id: "plannotator:msg_example", link: "javascript:alert(1)"), .plannotator(.init(id: "msg_example", originalURL: nil)))
        XCTAssertNil(try action(id: "plannotator:msg_bad/../../private"))
    }

    func testNewLetterInSameThreadCountsAsUnread() throws {
        func letter(time: String) throws -> ApiAttentionTicket {
            let bytes = try JSONSerialization.data(withJSONObject: [
                "id": "plannotator:msg_example", "kind": "thread", "created_at": time
            ])
            return try JSONDecoder().decode(ApiAttentionTicket.self, from: bytes)
        }
        let first = try letter(time: "2026-12-12T08:30:00Z")
        let second = try letter(time: "2026-12-12T08:31:00Z")
        let seen = AttentionInboxPolicy.seenAfterViewing([first], seen: [], limit: 400)
        XCTAssertEqual(first.action, second.action)
        XCTAssertEqual(AttentionInboxPolicy.unreadCount([first], seen: seen), 0)
        XCTAssertEqual(AttentionInboxPolicy.unreadCount([second], seen: seen), 1)
    }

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

    // Владелец 19.11.2026: во «Входящие» приходят три вида — вопрос роли,
    // заблокированная задача и системная тревога TaskFlow.
    func testBlockedTicketShowsReasonNotBoilerplate() {
        let json = """
        {"id":"blocked:t1","kind":"blocked","title":"Нужен доступ к роутеру",
         "body":"Работа остановлена — нужно ваше участие","role":"Разработчик",
         "task_id":"t1","created_at":"2026-11-19T08:00:00Z"}
        """
        let ticket = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(json.utf8))
        XCTAssertEqual(ticket.cardTitle, "Работа остановлена")
        XCTAssertEqual(ticket.cardSummary, "Нужен доступ к роутеру")
        XCTAssertEqual(ticket.action, .task("t1"))
        XCTAssertEqual(ticket.actionTitle, "Разобрать блокировку")
    }

    func testAlertTicketShowsWhatHappenedAndLinksCard() {
        let json = """
        {"id":"alert:a1","kind":"alert",
         "title":"Автослияние стоит: ветка роли не закрыта",
         "body":"## Что случилось\\nВетка висит три дня.\\n\\n## Что делать\\nСлить ветку в main.",
         "role":"TaskFlow","task_id":"card1","created_at":"2026-11-19T08:00:00Z"}
        """
        let ticket = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(json.utf8))
        XCTAssertTrue(ticket.isAlert)
        XCTAssertEqual(ticket.cardTitle, "Тревога TaskFlow")
        // Суть — из тела: сначала «что случилось», подзаголовки не вытаскиваем.
        XCTAssertEqual(ticket.cardSummary, "Ветка висит три дня.")
        XCTAssertEqual(ticket.action, .task("card1"))
        XCTAssertEqual(ticket.actionTitle, "Открыть карточку")
    }

    func testAlertWithoutCardHasNoAction() {
        let json = """
        {"id":"alert:a2","kind":"alert","title":"Очередь ролей стоит","body":"## Что делать\\nРазобрать очередь."}
        """
        let ticket = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(json.utf8))
        XCTAssertNil(ticket.action)
        XCTAssertNil(ticket.createdDate)
        XCTAssertEqual(ticket.cardSummary, "Разобрать очередь.")
    }

    // Неизвестный вид от нового сервера не должен ломать весь список.
    func testUnknownKindDecodesAndRendersNeutral() {
        let json = """
        {"id":"next:x","kind":"что-то новое","title":"Новый вид обращения","body":"Текст"}
        """
        let ticket = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(json.utf8))
        XCTAssertEqual(ticket.kindTitle, "Нужно решение")
        XCTAssertEqual(ticket.cardTitle, "Нужно решение")
        XCTAssertEqual(ticket.cardSummary, "Новый вид обращения")
    }

    // Заголовки групп и иконки для новых видов.
    func testSectionsKnowNewKinds() {
        let alert = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(
            #"{"id":"alert:a","kind":"alert","title":"Т","body":""}"#.utf8))
        let blocked = try! JSONDecoder().decode(ApiAttentionTicket.self, from: Data(
            #"{"id":"blocked:b","kind":"blocked","title":"Т","body":""}"#.utf8))
        XCTAssertEqual(AttentionTicketSection.grouping([alert]).first?.title, "Тревога TaskFlow")
        XCTAssertEqual(AttentionTicketSection.grouping([alert]).first?.symbol, "exclamationmark.triangle")
        XCTAssertEqual(AttentionTicketSection.grouping([blocked]).first?.symbol, "pause.circle")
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

    // MARK: - Красное число гаснет, когда владелец посмотрел (20.11.2026)

    private func seenFixture(_ id: String) throws -> ApiAttentionTicket {
        try JSONDecoder().decode(ApiAttentionTicket.self, from: Data(#"{"id":"\#(id)","kind":"question","title":"Т","body":"","created_at":"2026-11-20 10:00:00"}"#.utf8))
    }

    func testViewingMarksEverythingShownAsSeen() throws {
        let tickets = [try seenFixture("a"), try seenFixture("b"), try seenFixture("c")]
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(tickets, seen: ["a"]), 2)
        let seen = AttentionInboxPolicy.seenAfterViewing(tickets, seen: ["a"], limit: 400)
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(tickets, seen: seen), 0)
        let fresh = tickets + [try seenFixture("d")]
        XCTAssertEqual(AttentionInboxPolicy.unreadCount(fresh, seen: seen), 1, "новое обращение снова зажигает число")
    }

    func testViewingKeepsShownTicketsWhenSeenSetIsFull() throws {
        let tickets = [try seenFixture("a"), try seenFixture("b")]
        let old = Set((0..<5).map { "old\($0)" })
        let seen = AttentionInboxPolicy.seenAfterViewing(tickets, seen: old, limit: 4)
        XCTAssertEqual(seen.count, 4)
        XCTAssertTrue(seen.isSuperset(of: ["a", "b"]))
    }
}
