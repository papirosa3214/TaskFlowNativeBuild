import XCTest
@testable import TaskFlow

/// Сообщение исполнителю карточки (владелец 19.11.2026): чатов задач нет,
/// владелец пишет комментарий ленты с адресатом — ролью этапа. Проверяется
/// без симулятора: выбор адресата по этапам и тело запроса.
final class CardCommentTests: XCTestCase {

    private func stage(_ slot: String, _ role: String?, subtask: String? = nil) -> CardCommentStage {
        CardCommentStage(slotKey: slot, roleKey: role, roleTitle: role, subtaskID: subtask)
    }

    // MARK: - Адрес этапа

    func testStageTargetIsItsRole() {
        let target = CardCommentAddressing.target(
            stages: [stage("work", "builder", subtask: "s1")],
            currentSlot: nil,
            chosenSlot: nil
        )
        XCTAssertEqual(target?.roleKey, "builder")
        XCTAssertEqual(target?.subtaskID, "s1")
    }

    func testStageWithoutRoleIsNotAddressable() {
        let target = CardCommentAddressing.target(
            stages: [stage("work", nil)],
            currentSlot: nil,
            chosenSlot: nil
        )
        XCTAssertNil(target)
        XCTAssertEqual(CardCommentAddressing.addressable([stage("work", " ")]).count, 0)
    }

    // MARK: - Координация: текущий этап, выбор и молчание при нескольких

    func testCurrentStageWins() {
        let stages = [stage("build", "builder", subtask: "s1"), stage("verify", "critic_verifier", subtask: "s2")]
        let target = CardCommentAddressing.target(stages: stages, currentSlot: "verify", chosenSlot: nil)
        XCTAssertEqual(target?.roleKey, "critic_verifier")
        XCTAssertEqual(target?.subtaskID, "s2")
        XCTAssertFalse(CardCommentAddressing.needsChoice(stages: stages, currentSlot: "verify", chosenSlot: nil))
    }

    func testChosenStageBeatsCurrent() {
        let stages = [stage("build", "builder"), stage("verify", "critic_verifier")]
        let target = CardCommentAddressing.target(stages: stages, currentSlot: "verify", chosenSlot: "build")
        XCTAssertEqual(target?.roleKey, "builder")
        XCTAssertFalse(CardCommentAddressing.needsChoice(stages: stages, currentSlot: "verify", chosenSlot: "build"))
    }

    func testSeveralStagesWithoutCurrentRequireChoice() {
        let stages = [stage("build", "builder"), stage("verify", "critic_verifier")]
        XCTAssertNil(CardCommentAddressing.target(stages: stages, currentSlot: nil, chosenSlot: nil))
        XCTAssertTrue(CardCommentAddressing.needsChoice(stages: stages, currentSlot: nil, chosenSlot: nil))
    }

    func testSingleStageNeedsNoChoice() {
        let stages = [stage("build", "builder"), stage("chat", nil)]
        XCTAssertEqual(CardCommentAddressing.target(stages: stages, currentSlot: nil, chosenSlot: nil)?.roleKey, "builder")
        XCTAssertFalse(CardCommentAddressing.needsChoice(stages: stages, currentSlot: nil, chosenSlot: nil))
    }

    // MARK: - Тело запроса

    func testDraftCarriesAddresseeAndStep() throws {
        let target = try XCTUnwrap(CardCommentTarget.make(roleKey: "builder", roleTitle: "Разработчик", subtaskID: "s1"))
        let draft = try XCTUnwrap(CardCommentDraft(text: "  Сначала таблица  ", addressee: target))
        XCTAssertEqual(draft.text, "Сначала таблица")
        guard case .string(let text)? = draft.body["text"] else { return XCTFail("нет text") }
        XCTAssertEqual(text, "Сначала таблица")
        guard case .string(let addressee)? = draft.body["addressee"] else { return XCTFail("нет addressee") }
        XCTAssertEqual(addressee, "builder")
        guard case .string(let subtask)? = draft.body["subtask_id"] else { return XCTFail("нет subtask_id") }
        XCTAssertEqual(subtask, "s1")
        // Чат задачи не упоминается: маршрут только комментария карточки.
        XCTAssertNil(draft.body["chat_id"])
        XCTAssertNil(draft.body["recipient_subtask_id"])
    }

    func testDraftWithoutStepOmitsSubtaskId() throws {
        let target = try XCTUnwrap(CardCommentTarget.make(roleKey: "analyst"))
        let draft = try XCTUnwrap(CardCommentDraft(text: "Уточнение", addressee: target))
        XCTAssertNil(draft.body["subtask_id"])
    }

    func testEmptyTextOrMissingAddresseeIsNotSendable() {
        let target = try? CardCommentTarget.make(roleKey: "builder")
        XCTAssertNil(CardCommentDraft(text: "   ", addressee: target))
        XCTAssertNil(CardCommentDraft(text: "Текст", addressee: nil))
    }
}
