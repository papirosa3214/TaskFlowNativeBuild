import XCTest
@testable import TaskFlow

/// Витрина карточки и её ленты (владелец 19.11.2026): статус «ждёт ответа
/// владельца», подпись адресного комментария «X → Y», цитата ответа.
/// Проверяется без симулятора — стенд `Tools/test_task_card_feed.py` собирает
/// только модели и правила вида.
final class TaskCardFeedPresentationTests: XCTestCase {
    private func task(_ json: String) throws -> ApiTask {
        try JSONDecoder().decode(ApiTask.self, from: Data(json.utf8))
    }

    private func comment(_ json: String) throws -> ApiComment {
        try JSONDecoder().decode(ApiComment.self, from: Data(json.utf8))
    }

    // MARK: - Статус «ждёт ответа владельца»

    func testCardDecodesAwaitingOwnerAndQuestion() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"active","awaiting_owner":true,"clarification_question":"Какой срок нужен?"}"#)
        XCTAssertTrue(task.awaitingOwner)
        XCTAssertEqual(task.clarificationQuestion, "Какой срок нужен?")
        XCTAssertTrue(TaskOwnerQuestion.showsStatus(task))
        XCTAssertEqual(TaskOwnerQuestion.question(task), "Какой срок нужен?")
    }

    func testListDecodesAwaitingOwnerAsInteger() throws {
        // Списки отдают INTEGER 0|1 (сервер `bc01e176`), карточка — boolean.
        let task = try task(#"{"id":"t1","title":"Задача","status":"active","awaiting_owner":1,"clarification_question":"Что делать?"}"#)
        XCTAssertTrue(task.awaitingOwner)
        XCTAssertTrue(TaskOwnerQuestion.showsStatus(task))
    }

    func testOldServerResponseHasNoOwnerStatus() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"active"}"#)
        XCTAssertFalse(task.awaitingOwner)
        XCTAssertNil(task.clarificationQuestion)
        XCTAssertFalse(TaskOwnerQuestion.showsStatus(task))
        XCTAssertNil(TaskOwnerQuestion.question(task))
    }

    func testCompletedTaskNeverWaitsForOwner() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"completed","awaiting_owner":1,"clarification_question":"Что делать?"}"#)
        // Сервер поле отдал, но завершённая карточка вопроса не ждёт.
        XCTAssertTrue(task.awaitingOwner)
        XCTAssertFalse(TaskOwnerQuestion.showsStatus(task))
        XCTAssertNil(TaskOwnerQuestion.question(task))
    }

    func testBlankQuestionIsNotShown() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"active","awaiting_owner":1,"clarification_question":"   "}"#)
        XCTAssertTrue(TaskOwnerQuestion.showsStatus(task))
        XCTAssertNil(TaskOwnerQuestion.question(task))
    }

    func testQuestionIsTrimmed() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"active","awaiting_owner":1,"clarification_question":"  Какой срок?  "}"#)
        XCTAssertEqual(TaskOwnerQuestion.question(task), "Какой срок?")
    }

    func testCardReencodesOwnerStatus() throws {
        let task = try task(#"{"id":"t1","title":"Задача","status":"active","awaiting_owner":1,"clarification_question":"Что делать?"}"#)
        let data = try JSONEncoder().encode(task)
        let again = try JSONDecoder().decode(ApiTask.self, from: data)
        XCTAssertTrue(again.awaitingOwner)
        XCTAssertEqual(again.clarificationQuestion, "Что делать?")
    }

    // MARK: - Адресный комментарий и ответ

    func testCommentDecodesAddresseeAndReply() throws {
        let comment = try comment(#"{"id":"c2","text":"Отвечаю","addressee_id":"role_dev","addressee_name":"Разработчик","addressee_role":"developer","reply_to_id":"c1"}"#)
        XCTAssertEqual(comment.addresseeId, "role_dev")
        XCTAssertEqual(comment.addresseeName, "Разработчик")
        XCTAssertEqual(comment.addresseeRole, "developer")
        XCTAssertEqual(comment.replyToId, "c1")
    }

    func testOldCommentHasNoAddressee() throws {
        let comment = try comment(#"{"id":"c1","text":"Просто комментарий"}"#)
        XCTAssertNil(comment.addresseeId)
        XCTAssertNil(comment.replyToId)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Система")
        XCTAssertNil(TaskFeedAuthor.replyQuote(comment, in: [comment]))
    }

    func testAddressedCommentIsMarkedWhoAskedWhom() throws {
        let comment = try comment(#"{"id":"c2","text":"Уточни","user_id":"role_research","user_name":"Исследователь","addressee_id":"role_dev","addressee_name":"Разработчик"}"#)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Исследователь → Разработчик")
    }

    func testAddresseeFallsBackToRoleKey() throws {
        let comment = try comment(#"{"id":"c2","text":"Уточни","user_name":"Исследователь","addressee_id":"role_dev","addressee_role":"developer"}"#)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Исследователь → developer")
    }

    func testAddresseeFallsBackToRoleWord() throws {
        let comment = try comment(#"{"id":"c2","text":"Уточни","user_name":"Исследователь","addressee_id":"role_dev"}"#)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Исследователь → роли")
    }

    func testCommentToYourselfHasNoArrow() throws {
        let comment = try comment(#"{"id":"c2","text":"Заметка","user_id":"role_dev","user_name":"Разработчик","addressee_id":"role_dev"}"#)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Разработчик")
    }

    func testOrdinaryCommentKeepsPlainAuthor() throws {
        let comment = try comment(#"{"id":"c1","text":"Готово","user_name":"Разработчик"}"#)
        XCTAssertEqual(TaskFeedAuthor.line(comment), "Разработчик")
    }

    func testReplyQuoteShowsQuestionAndAuthor() throws {
        let question = try comment(#"{"id":"c1","text":"Какой срок нужен?\nПодробности ниже","user_name":"Разработчик"}"#)
        let answer = try comment(#"{"id":"c2","text":"Две недели","reply_to_id":"c1"}"#)
        XCTAssertEqual(
            TaskFeedAuthor.replyQuote(answer, in: [question, answer]),
            "В ответ на: Какой срок нужен? · Разработчик"
        )
    }

    func testReplyQuoteSurvivesMissingQuestion() throws {
        let answer = try comment(#"{"id":"c2","text":"Две недели","reply_to_id":"gone"}"#)
        XCTAssertEqual(TaskFeedAuthor.replyQuote(answer, in: [answer]), "В ответ на: сообщение")
    }

    func testReplyQuoteWithoutText() throws {
        let document = try comment(#"{"id":"c1","text":"","user_name":"Разработчик"}"#)
        let answer = try comment(#"{"id":"c2","text":"Ответ","reply_to_id":"c1"}"#)
        XCTAssertEqual(TaskFeedAuthor.replyQuote(answer, in: [document, answer]), "В ответ на: сообщение · Разработчик")
    }

    func testExcerptCutsLongLine() {
        let long = String(repeating: "а", count: 200)
        let cut = TaskFeedAuthor.excerpt(long)
        XCTAssertEqual(cut?.count, 141)
        XCTAssertTrue(cut?.hasSuffix("…") == true)
    }

    func testExcerptSkipsBlankLines() {
        XCTAssertEqual(TaskFeedAuthor.excerpt("\n\n  Первая строка  \nВторая"), "Первая строка")
        XCTAssertNil(TaskFeedAuthor.excerpt("   \n\t"))
    }

    // MARK: - Статус слияния как у pull request

    func testMergeStatusDecodesAndMapsToText() throws {
        let merging = try task(#"{"id":"t1","title":"З","status":"active","merge_status":"merging"}"#)
        XCTAssertEqual(merging.mergeStatus, "merging")
        XCTAssertEqual(TaskMergeStatus(serverValue: merging.mergeStatus)?.text, "Сливается")
        XCTAssertEqual(TaskMergeStatus(serverValue: "merged")?.text, "Влито в main")
        XCTAssertEqual(TaskMergeStatus(serverValue: "merged")?.icon, "arrow.triangle.merge")
        XCTAssertEqual(TaskMergeStatus(serverValue: "problem")?.text, "Слияние не прошло")
    }

    func testNoMergeStatusMeansNoTag() throws {
        let plain = try task(#"{"id":"t1","title":"З","status":"active"}"#)
        XCTAssertNil(plain.mergeStatus)
        XCTAssertNil(TaskMergeStatus(serverValue: plain.mergeStatus))
        XCTAssertNil(TaskMergeStatus(serverValue: ""))
        XCTAssertNil(TaskMergeStatus(serverValue: "unknown"))
    }
}
