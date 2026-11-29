import XCTest

/// Логика постраничной карточки вопроса (29.11.2026): страницы, подсказка
/// вместо молчащей кнопки и черновик, который переживает перерисовку ленты.
final class RoleQuestionDraftTests: XCTestCase {
    private func item(_ question: String, multi: Bool = false) -> ChatQuestionItem {
        ChatQuestionItem(question: question,
                         options: [ChatQuestionOption(label: "A", description: nil),
                                   ChatQuestionOption(label: "B", description: nil)],
                         multiSelect: multi)
    }

    private func question(_ items: [ChatQuestionItem], id: String = "q1") -> ChatQuestion {
        ChatQuestion(id: id, status: "open", questions: items)
    }

    func testPagesFollowQuestions() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2"), item("3")]))
        XCTAssertEqual(draft.pageCount, 3)
        XCTAssertEqual(draft.page, 0)
        XCTAssertTrue(draft.next())
        XCTAssertEqual(draft.page, 1)
        XCTAssertTrue(draft.next())
        XCTAssertTrue(draft.isLastPage)
        XCTAssertFalse(draft.next())
    }

    func testPreviousDoesNotGoBelowFirstPage() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2")], id: "q-prev"))
        draft.previous()
        XCTAssertEqual(draft.page, 0)
    }

    func testAnswerRequiresEveryQuestion() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2")], id: "q-all"))
        XCTAssertFalse(draft.canSend)
        XCTAssertEqual(draft.unansweredCount, 2)
        XCTAssertNotNil(draft.sendHint)
        draft.select(index: 0, label: "A", multi: false)
        XCTAssertFalse(draft.canSend)
        XCTAssertEqual(draft.unansweredCount, 1)
        draft.setCustom(index: 1, text: "своё")
        XCTAssertTrue(draft.canSend)
        XCTAssertNil(draft.sendHint)
    }

    func testWhitespaceOnlyCustomIsNotAnAnswer() {
        let draft = RoleQuestionDraft.shared(for: question([item("1")], id: "q-space"))
        draft.setCustom(index: 0, text: "   \n ")
        XCTAssertFalse(draft.isAnswered(0))
        XCTAssertFalse(draft.canSend)
        XCTAssertEqual(draft.trimmedNote, nil)
    }

    func testSingleChoiceAdvancesPage() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2")], id: "q-adv"))
        draft.select(index: 0, label: "A", multi: false)
        draft.advanceIfAnswered()
        XCTAssertEqual(draft.page, 1)
    }

    func testMultiChoiceStaysOnPage() {
        let draft = RoleQuestionDraft.shared(for: question([item("1", multi: true), item("2")], id: "q-multi"))
        draft.select(index: 0, label: "A", multi: true)
        draft.select(index: 0, label: "B", multi: true)
        XCTAssertEqual(draft.selected[0], ["A", "B"])
        // Отметку нескольких не листаем: иначе второй вариант не набрать.
        XCTAssertEqual(draft.page, 0)
    }

    func testSingleChoiceTogglesOff() {
        let draft = RoleQuestionDraft.shared(for: question([item("1")], id: "q-toggle"))
        draft.select(index: 0, label: "A", multi: false)
        draft.select(index: 0, label: "A", multi: false)
        XCTAssertTrue((draft.selected[0] ?? []).isEmpty)
    }

    /// Главный дефект владельца: строку ленты пересоздали — введённое пропало.
    func testDraftSurvivesRowRecreation() {
        let card = question([item("1"), item("2")], id: "q-survive")
        let first = RoleQuestionDraft.shared(for: card)
        first.setCustom(index: 0, text: "мой вариант")
        first.note = "заметка"
        first.next()

        let second = RoleQuestionDraft.shared(for: card)
        XCTAssertTrue(first === second)
        XCTAssertEqual(second.customText(index: 0), "мой вариант")
        XCTAssertEqual(second.note, "заметка")
        XCTAssertEqual(second.page, 1)
    }

    func testDifferentQuestionsHaveDifferentDrafts() {
        let a = RoleQuestionDraft.shared(for: question([item("1")], id: "q-a"))
        let b = RoleQuestionDraft.shared(for: question([item("1")], id: "q-b"))
        XCTAssertFalse(a === b)
        a.setCustom(index: 0, text: "A")
        XCTAssertEqual(b.customText(index: 0), "")
    }

    func testEntriesMatchServerShape() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2")], id: "q-entries"))
        draft.select(index: 0, label: "B", multi: false)
        draft.setCustom(index: 1, text: " своё ")
        let entries = draft.entries()
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].questionIndex, 0)
        XCTAssertEqual(entries[0].selected, ["B"])
        XCTAssertNil(entries[0].custom)
        XCTAssertEqual(entries[1].selected, [])
        XCTAssertEqual(entries[1].custom, "своё")
    }

    func testPageCountShrinkKeepsPageInRange() {
        let draft = RoleQuestionDraft.shared(for: question([item("1"), item("2")], id: "q-shrink"))
        draft.next()
        draft.syncPageCount(1)
        XCTAssertEqual(draft.page, 0)
        XCTAssertEqual(draft.pageCount, 1)
    }

    func testSubmittedFlag() {
        let draft = RoleQuestionDraft.shared(for: question([item("1")], id: "q-sent"))
        XCTAssertFalse(draft.submitted)
        draft.markSubmitted()
        XCTAssertTrue(draft.submitted)
    }
}
