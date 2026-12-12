import XCTest

/// Accessibility-тесты (задание Б5): `performAccessibilityAudit` (XCUITest, iOS 17+)
/// на ключевых экранах + smoke-проверки, что у значимых кнопок есть label/identifier.
///
/// Замечание из задания: «отсутствие меток мешало тестам в А1/А2» — здесь
/// просто перечисляем проблемы, починка отдельная (Б5 как покрытие).
final class AccessibilityTests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    private func запустить() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-taskflow_today_layout", "list"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Обзор"].waitForExistence(timeout: 25),
                      "Приложение не дошло до стартового экрана")
        return app
    }

    /// Полный audit на «Обзоре»: самый насыщенный экран.
    /// По решению владельца (01.09.2026): исключаем Dynamic Type из аудита —
    /// вся дизайн-система на фиксированных .font(.system(size: N)), чтобы пиксель
    /// в пиксель совпадать с вебом. 105 из 142 нарушений были Dynamic Type.
    func testAuditОбзор() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit требует iOS 17+")
        }
        let app = запустить()
        try app.performAccessibilityAudit(for: .all.subtracting(.dynamicType))
    }

    func testAuditСписокЧатов() throws {
        guard #available(iOS 17.0, *) else {
            throw XCTSkip("performAccessibilityAudit требует iOS 17+")
        }
        let app = запустить()
        let chats = app.buttons["overview.chats"]
        XCTAssertTrue(chats.waitForExistence(timeout: 10))
        chats.tap()
        XCTAssertTrue(app.buttons["chats.menu"].waitForExistence(timeout: 10))
        try app.performAccessibilityAudit(for: .all.subtracting(.dynamicType))
    }

    // MARK: - smoke-проверки меток и identifier'ов

    func testNoLegacyBottomTabBarOnOverview() {
        let app = запустить()
        XCTAssertFalse(app.buttons["tab.add"].exists)
        XCTAssertFalse(app.buttons["tab.directory"].exists)
    }
}
