import XCTest
@testable import TaskFlow

final class WorkflowConfigInputTests: XCTestCase {
    func testConditionAndLoopHaveDifferentDefaults() {
        XCTAssertEqual(WorkflowConfigInput.conditionOperator(nil, isLoop: false), "exists")
        XCTAssertEqual(WorkflowConfigInput.conditionOperator(nil, isLoop: true), "")
        XCTAssertEqual(WorkflowConfigInput.conditionOperator("equals", isLoop: true), "equals")
    }

    func testAttachmentsDefaultMatchesServer() {
        XCTAssertTrue(WorkflowConfigInput.includeTaskAttachments(nil))
        XCTAssertTrue(WorkflowConfigInput.includeTaskAttachments(true))
        XCTAssertFalse(WorkflowConfigInput.includeTaskAttachments(false))
    }

    func testKeepsWhitespaceWhileTyping() {
        XCTAssertEqual(WorkflowConfigInput.text("Проверить "), "Проверить ")
        XCTAssertEqual(WorkflowConfigInput.text("Первая строка\n"), "Первая строка\n")
        XCTAssertNil(WorkflowConfigInput.text(" \n"))
    }
}
