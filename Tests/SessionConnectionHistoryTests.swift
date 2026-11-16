#if os(macOS)
import XCTest

/// Соединение и история сессии: возврат из дочерней сессии возвращает живую
/// связь, а новый вопрос не стирает прошлый сохранённый ответ.
/// Ревью 16.11.2026 (`e54db3c5`), пункты 1 и 2.
///
/// Собирается стендом `Tools/test_session_connection_history.py`: настоящие
/// `open(sessionID:)`, `disconnect()`, `connectRealtime()` и `displayRows`
/// вставлены в фикстуру `SessionConnectionHarness`.
final class SessionConnectionHistoryTests: XCTestCase {
    private func user(_ id: String, _ text: String) -> SessionFeedRow {
        .user(id: id, text: text)
    }

    private func reply(_ id: String, _ text: String) -> SessionFeedRow {
        .reply(id: id, reply: text)
    }

    private func ids(_ rows: [SessionFeedRow]) -> [String] { rows.map(\.id) }

    // MARK: - 1. Возврат на экран возвращает живое соединение

    @MainActor func testReopenAfterDisconnectRestoresRealtimeAndRecoversMissedEvents() {
        let harness = SessionConnectionHarness()
        harness.openNow(sessionID: "s1")
        harness.simulateConnectedNow()

        XCTAssertEqual(harness.realtime.connectCalls, 1, "первый вход поднимает связь один раз")
        XCTAssertEqual(harness.realtime.socketOpens, 1)
        XCTAssertTrue(harness.realtime.wantsConnection)
        XCTAssertEqual(harness.recoverCalls, 0, "первое подключение — не восстановление после разрыва")

        // `onDisappear` экрана сессии: уход в дочернюю сессию закрывает сокет.
        harness.disconnect()
        XCTAssertFalse(harness.realtime.wantsConnection)
        XCTAssertEqual(harness.realtime.disconnectCalls, 1)

        // Возврат из дочерней сессии: тот же parent-снимок и тот же экземпляр модели.
        harness.openNow(sessionID: "s1")
        XCTAssertTrue(harness.realtime.wantsConnection, "возврат обязан вернуть сокет, иначе живого ответа нет")
        XCTAssertEqual(harness.realtime.connectCalls, 2)
        XCTAssertEqual(harness.realtime.socketOpens, 2, "после разрыва сокет открывается заново")

        harness.simulateConnectedNow()
        XCTAssertEqual(harness.recoverCalls, 1, "после разрыва пропущенные события догоняются")
    }

    @MainActor func testEventsAfterReopenReachModel() {
        let harness = SessionConnectionHarness()
        harness.openNow(sessionID: "s1")
        harness.simulateConnectedNow()
        harness.disconnect()
        harness.openNow(sessionID: "s1")
        harness.simulateConnectedNow()

        harness.realtime.deliver(FixtureEvent(name: "message_end"))
        XCTAssertEqual(harness.received.map(\.name), ["message_end"],
                       "после возврата события должны доходить до модели")
    }

    @MainActor func testReopenWhileConnectedDoesNotOpenSecondSocket() {
        let harness = SessionConnectionHarness()
        harness.openNow(sessionID: "s1")
        harness.simulateConnectedNow()
        // Сокет уже открыт: повторный вход не поднимает второй.
        harness.openNow(sessionID: "s1")

        XCTAssertEqual(harness.realtime.socketOpens, 1, "второй сокет не открывается")
        XCTAssertEqual(harness.recoverCalls, 0, "без разрыва догонять нечего")
    }

    @MainActor func testOpenWithoutSessionIDAlsoReconnects() {
        let harness = SessionConnectionHarness()
        harness.openNow(sessionID: nil)
        harness.simulateConnectedNow()
        XCTAssertEqual(harness.apiClient.createCalls, 1)

        harness.disconnect()
        harness.openNow(sessionID: nil)
        XCTAssertTrue(harness.realtime.wantsConnection, "новая сессия после разрыва тоже поднимает связь")
        XCTAssertEqual(harness.apiClient.createCalls, 2)
    }

    // MARK: - 2. Новый вопрос не стирает прошлый сохранённый ответ

    @MainActor func testNewLiveQuestionKeepsPreviousSavedAnswer() {
        let harness = SessionConnectionHarness()
        // Снимок ещё старый: прошлый обмен. Новый вопрос пришёл только событиями.
        harness.feedRows = [user("u1", "Первый вопрос"), reply("a1", "Прошлый ответ")]
        harness.liveFeedRows = [user("u2", "Новый вопрос")]
        harness.liveTurnPresent = true

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "u2"],
                       "ответ на прошлый вопрос не должен исчезать из-за нового живого вопроса")
    }

    @MainActor func testSnapshotEchoOfCurrentQuestionIsNotDuplicated() {
        let harness = SessionConnectionHarness()
        // Снимок уже содержит текущий вопрос; событие принесло его же.
        harness.feedRows = [user("u1", "Первый"), reply("a1", "Ответ"), user("u2", "Новый вопрос")]
        harness.liveFeedRows = [user("u2", "Новый вопрос")]
        harness.liveTurnPresent = true

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "u2"],
                       "текущий вопрос печатается один раз")
    }

    @MainActor func testSameTextQuestionKeepsPreviousAnswer() {
        let harness = SessionConnectionHarness()
        // Владелец повторил тот же текст: совпадение по тексту не повод резать снимок.
        harness.feedRows = [user("u1", "да"), reply("a1", "Прошлый ответ")]
        harness.liveFeedRows = [user("u2", "да")]
        harness.liveTurnPresent = true

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "u2"],
                       "прошлый ответ на тот же текст остаётся")
    }

    @MainActor func testLiveQuestionEchoRecognisedByIDAcrossDifferentText() {
        let harness = SessionConnectionHarness()
        harness.feedRows = [user("u1", "Первый"), reply("a1", "Ответ"), user("e2", "Новый вопрос")]
        harness.liveFeedRows = [user("e2", "Новый вопрос (черновик события)")]
        harness.liveTurnPresent = true

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "e2"],
                       "то же сообщение по id не печатается дважды")
    }

    @MainActor func testPartialCurrentReplyFromSnapshotIsTrimmed() {
        let harness = SessionConnectionHarness()
        harness.feedRows = [
            user("u1", "Первый"), reply("a1", "Старый ответ"),
            user("e2", "Новый вопрос"), reply("cur", "Печатается сейчас"),
        ]
        harness.liveFeedRows = [user("e2", "Новый вопрос")]
        harness.liveTurnPresent = true

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "e2"],
                       "живой ход показывает текущий ответ сам, дубля из снимка нет")
    }

    @MainActor func testPendingOutgoingIsAppendedOnce() {
        let harness = SessionConnectionHarness()
        harness.feedRows = [user("u1", "Первый"), reply("a1", "Ответ")]
        harness.pendingOutgoing = "Ещё вопрос"

        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "pending-outgoing"])

        // Сервер уже вернул это сообщение в снимке — второй раз не добавляем.
        harness.feedRows = [user("u1", "Первый"), reply("a1", "Ответ"), user("u2", "Ещё вопрос")]
        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "u2"])
    }
    @MainActor func testRefreshedSnapshotDoesNotDuplicateRetainedLiveAnswer() {
        let harness = SessionConnectionHarness()
        // installSnapshot сбрасывает state.messages, но сохраняет живой ход.
        harness.feedRows = [user("u1", "Первый"), reply("a1", "Ответ"),
                            user("u2", "Второй"), reply("a2", "Ответ второго хода")]
        harness.liveFeedRows = []
        harness.liveTurnPresent = true
        XCTAssertEqual(ids(harness.displayRows), ["u1", "a1", "u2"],
                       "a2 уже показан сохранённым живым ходом, история не должна его дублировать")
    }

}

#endif
