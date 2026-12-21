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

    func testNodeCardExplainsSourceAndKeepsTechnicalFieldsOutOfResult() {
        let config: [String: JSONValue] = ["source": .string("artifacts.internal_ref")]
        let purpose = FactoryNodeCardText.purpose(kind: .condition, config: config)
        XCTAssertTrue(purpose.contains("предыдущих этапов"))
        XCTAssertFalse(purpose.contains("internal_ref"))
        XCTAssertNil(FactoryNodeCardText.result(kind: .context, output: .object(["refs": .string("internal")])))
        XCTAssertEqual(
            FactoryNodeCardText.result(kind: .condition, output: .object(["result": .bool(false), "branch": .string("internal")])),
            "Условие не выполнено: ветка «Нет»."
        )
    }

    func testNodeCardExplainsAttachmentAndLoopSettings() {
        XCTAssertTrue(FactoryNodeCardText.purpose(kind: .attachment, config: [:]).contains("вложения задачи"))
        XCTAssertTrue(FactoryNodeCardText.purpose(kind: .attachment, config: ["include_task_attachments": .bool(false)]).contains("не используются"))
        XCTAssertTrue(FactoryNodeCardText.purpose(kind: .loop, config: ["max_iterations": .number(5)]).contains("до 5 раз"))
    }

    func testKeepsWhitespaceWhileTyping() {
        XCTAssertEqual(WorkflowConfigInput.text("Проверить "), "Проверить ")
        XCTAssertEqual(WorkflowConfigInput.text("Первая строка\n"), "Первая строка\n")
        XCTAssertNil(WorkflowConfigInput.text(" \n"))
    }
}
