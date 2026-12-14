import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

/// Правило показа быстрых вариантов ответа (26.10.2026).
///
/// Варианты принадлежат последнему ВИДИМОМУ сообщению ленты, если оно не
/// моё. Раньше правило брало последнее СЫРОЕ сообщение и дополнительно
/// требовало совпадения с последним видимым: следом лежала скрытая строка
/// координации или дубль доигранного живого хода — проверка не проходила,
/// вопрос стоял прямо над плашками, а кнопок не было.
final class ChatQuickReplyPolicyTests: XCTestCase {

    private struct Message: QuickReplyMessage {
        let id: String
        let fromUserID: String?
        let quickReplies: [String]?
    }

    private func message(_ id: String, _ from: String?, _ replies: [String]? = nil) -> Message {
        Message(id: id, fromUserID: from, quickReplies: replies)
    }

    /// Служебная строка скрыта из ленты — варианты вопроса остаются.
    func testVariantsStayWhenServiceRowIsHidden() {
        let question = message("q", "role_secretary", ["Да", "Нет"])
        // Видимая лента: только вопрос. Скрытая строка координации в неё не входит.
        XCTAssertEqual(ChatQuickReplyPolicy.replies(for: question, in: [question], ownerID: "u1"),
                       ["Да", "Нет"])
    }

    /// Свой ответ снимает актуальность вариантов.
    func testOwnerReplyRemovesVariants() {
        let question = message("q", "role_secretary", ["Да", "Нет"])
        let owner = message("o", "u1", nil)
        XCTAssertNil(ChatQuickReplyPolicy.replies(for: question, in: [question, owner], ownerID: "u1"))
    }

    /// Варианты принадлежат СВОЕМУ сообщению (26.10.2026, жалоба владельца:
    /// «плашки видны только у последнего сообщения»). Ответ роли, пришедший
    /// ПОЗЖЕ, не отменяет варианты вопроса — он живёт у своего сообщения.
    func testVariantsSurviveLaterRoleMessage() {
        let question = message("q", "role_secretary", ["Да", "Нет"])
        let reply = message("r", "role_secretary", nil)
        XCTAssertEqual(ChatQuickReplyPolicy.replies(for: question, in: [question, reply], ownerID: "u1"),
                       ["Да", "Нет"])
    }

    /// Два предложения роли — у каждого свои варианты (владелец отвечает на
    /// конкретный вопрос, а не на «последний вообще»).
    func testEachProposalKeepsItsOwnVariants() {
        let first = message("q1", "role_secretary", ["Да"])
        let second = message("q2", "role_secretary", ["Первый", "Второй"])
        let feed = [first, second]
        XCTAssertEqual(ChatQuickReplyPolicy.replies(for: first, in: feed, ownerID: "u1"), ["Да"])
        XCTAssertEqual(ChatQuickReplyPolicy.replies(for: second, in: feed, ownerID: "u1"),
                       ["Первый", "Второй"])
    }

    /// Ответ владельца снимает актуальность вариантов вопроса — даже если
    /// между вопросом и ответом стоял ответ роли.
    func testOwnerReplyAfterRoleMessageStillRemovesVariants() {
        let question = message("q", "role_secretary", ["Да", "Нет"])
        let reply = message("r", "role_secretary", nil)
        let owner = message("o", "u1", nil)
        XCTAssertNil(ChatQuickReplyPolicy.replies(for: question, in: [question, reply, owner], ownerID: "u1"))
    }

    func testAtMostThreeVariants() {
        let question = message("q", "role_secretary", ["1", "2", "3", "4"])
        XCTAssertEqual(ChatQuickReplyPolicy.replies(for: question, in: [question], ownerID: "u1"),
                       ["1", "2", "3"])
    }

    /// Быстрые ответы на всю ленту за один проход (владелец 19.11.2026).
    /// Прежняя проверка на каждую строку просматривала всю ленту — O(n²).
    /// Набор тот же, что у `replies(for:in:ownerID:)`, по каждому сообщению.
    func testMapMatchesPerMessageRule() {
        let q1 = message("q1", "role_secretary", ["Да"])
        let r1 = message("r1", "role_secretary", nil)
        let q2 = message("q2", "role_secretary", ["1", "2", "3", "4"])
        let own = message("o", "u1", ["Нет"])
        let q3 = message("q3", "role_secretary", ["Первый"])
        let feed = [q1, r1, q2, own, q3]
        let map = ChatQuickReplyPolicy.repliesByMessage(in: feed, ownerID: "u1")
        XCTAssertNil(map["q1"], "ответ владельца позже снимает варианты")
        XCTAssertNil(map["r1"])
        XCTAssertNil(map["q2"], "ответ владельца позже снимает варианты")
        XCTAssertNil(map["o"])
        XCTAssertEqual(map["q3"], ["Первый"], "после своего ответа варианты живые")
        for item in feed {
            XCTAssertEqual(map[item.id], ChatQuickReplyPolicy.replies(for: item, in: feed, ownerID: "u1"))
        }
        // Без своего ответа варианты есть у каждого сообщения с вариантами.
        let open = [q1, r1, q2]
        let openMap = ChatQuickReplyPolicy.repliesByMessage(in: open, ownerID: "u1")
        XCTAssertEqual(openMap["q1"], ["Да"])
        XCTAssertEqual(openMap["q2"], ["1", "2", "3"], "не больше трёх вариантов")
        XCTAssertNil(openMap["r1"])
        for item in open {
            XCTAssertEqual(openMap[item.id], ChatQuickReplyPolicy.replies(for: item, in: open, ownerID: "u1"))
        }
    }

    func testComposerTakesNewestUnansweredSetAndKeepsOriginalLabels() {
        let older = message("older", "role_secretary", ["Старый"])
        let newest = message("newest", "role_hermes", ["Первый длинный ответ", "Второй", "Третий", "Четвёртый"])
        let progress = message("progress", "role_hermes", nil)
        let feed = [older, newest, progress]
        let active = ChatQuickReplyPolicy.repliesByMessage(in: feed, ownerID: "u1")
        let selection = ChatQuickReplyPolicy.latest(inNewestFirst: feed.reversed().map(\.id), active: active)
        XCTAssertEqual(selection?.messageID, "newest")
        XCTAssertEqual(selection?.replies, ["Первый длинный ответ", "Второй", "Третий"])
    }

    func testComposerDoesNotBringBackEarlierSetsAfterOwnReply() {
        let question = message("q", "role_hermes", ["Да", "Нет"])
        let owner = message("answer", "u1", nil)
        let feed = [question, owner]
        let active = ChatQuickReplyPolicy.repliesByMessage(in: feed, ownerID: "u1")
        XCTAssertNil(ChatQuickReplyPolicy.latest(inNewestFirst: feed.reversed().map(\.id), active: active))
    }

    /// Без владельца (неизвестный пользователь) правило то же, что в одиночной
    /// проверке: сообщение «ни от кого» своё и вариантов не даёт.
    func testMapWithoutOwnerMatchesSingleRule() {
        let question = message("q", "role_secretary", ["Да", "Нет"])
        let anon = message("a", nil, ["Да"])
        let map = ChatQuickReplyPolicy.repliesByMessage(in: [question, anon], ownerID: nil)
        XCTAssertNil(map["q"], "сообщение «ни от кого» считается своим и снимает варианты")
        XCTAssertNil(map["a"])
    }

    func testOwnMessageAndEmptyVariantsShowNothing() {
        let own = message("o", "u1", ["1"])
        XCTAssertNil(ChatQuickReplyPolicy.replies(for: own, in: [own], ownerID: "u1"))
        let empty = message("q", "role_secretary", [])
        XCTAssertNil(ChatQuickReplyPolicy.replies(for: empty, in: [empty], ownerID: "u1"))
        let none = message("q", "role_secretary", nil)
        XCTAssertNil(ChatQuickReplyPolicy.replies(for: none, in: [none], ownerID: "u1"))
    }
}
