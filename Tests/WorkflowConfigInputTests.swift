import XCTest
@testable import TaskFlow

final class WorkflowConfigInputTests: XCTestCase {
    func testKeepsWhitespaceWhileTyping() {
        XCTAssertEqual(WorkflowConfigInput.text("Проверить "), "Проверить ")
        XCTAssertEqual(WorkflowConfigInput.text("Первая строка\n"), "Первая строка\n")
        XCTAssertNil(WorkflowConfigInput.text(" \n"))
    }
}
