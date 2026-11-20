import XCTest

/// Замер нагрузки чата на физическом iPhone (владелец 19.11.2026: «листай всё
/// на телефоне, как это делал Codex»). Только измерение: код приложения не
/// меняется. Открывает реальный чат, листает историю вверх и вниз, а во втором
/// тесте отправляет короткое сообщение и меряет печать ответа роли.
final class ChatPerfDeviceUITests: XCTestCase {
    private let chatID = "337a6217-686c-4d1e-9f53-1e89e6ee6d7f"

    private func openChat(_ app: XCUIApplication) {
        app.launchEnvironment["TASKFLOW_DEBUG_ROUTE"] = "chat"
        app.launch()
        let row = app.descendants(matching: .any)["chats.room.\(chatID)"].firstMatch
        if row.waitForExistence(timeout: 30) {
            row.tap()
        } else {
            let first = app.cells.firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 10), "нет ни одной строки чата")
            first.tap()
        }
        let feed = app.descendants(matching: .any)["chat.feed"].firstMatch
        _ = feed.waitForExistence(timeout: 20)
        sleep(4)
    }

    func testScrollHistory() {
        let app = XCUIApplication()
        openChat(app)
        let metrics: [XCTMetric] = [XCTCPUMetric(application: app), XCTMemoryMetric(application: app), XCTClockMetric()]
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: metrics, options: options) {
            for _ in 0..<8 { app.swipeDown(velocity: .fast) }
            for _ in 0..<8 { app.swipeUp(velocity: .fast) }
        }
    }

    func testStreamingReply() {
        let app = XCUIApplication()
        openChat(app)
        let field = app.descendants(matching: .any)["chat.message"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "нет поля ввода")
        field.tap()
        field.typeText("No tools, plain text only: explain in four paragraphs how a cache differs from a buffer.")
        let metrics: [XCTMetric] = [XCTCPUMetric(application: app), XCTMemoryMetric(application: app), XCTClockMetric()]
        measure(metrics: metrics, options: { let o = XCTMeasureOptions(); o.iterationCount = 1; return o }()) {
            let send = app.buttons["chat.send"].firstMatch
            if send.exists { send.tap() } else { app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Отправ' OR label CONTAINS[c] 'Send'")).firstMatch.tap() }
            sleep(40)
        }
    }
}
