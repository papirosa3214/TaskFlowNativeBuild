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

    func testCatalogHidesOnlyVerifiedCopiesAndKeepsCurrentTemplate() throws {
        func summary(_ slug: String, _ version: Int) throws -> ApiFactoryTemplateSummary {
            try JSONDecoder().decode(ApiFactoryTemplateSummary.self, from: JSONSerialization.data(withJSONObject: [
                "id": slug, "slug": slug, "version": version, "name": "Проверка", "status": "published"
            ]))
        }
        func template(_ slug: String, _ version: Int, _ event: String, kind: String = "dag") throws -> ApiFactoryTemplate {
            try JSONDecoder().decode(ApiFactoryTemplate.self, from: JSONSerialization.data(withJSONObject: [
                "id": slug, "slug": slug, "version": version, "name": "Проверка", "status": "published", "kind": kind,
                "nodes": [["key": "start", "kind": "trigger", "title": "Пуск", "config": ["event": event], "output_contract": [:]]],
                "edges": [], "finish_policy": "auto"
            ]))
        }
        let rows = try [summary("a", 1), summary("b", 2)]
        let a = try template("a", 1, "manual")
        let identical = try template("b", 2, "manual")
        let different = try template("b", 2, "other")
        let script = try template("b", 2, "manual", kind: "script")
        func slugs(_ loaded: [String: ApiFactoryTemplate], selected: String? = nil) -> [String] {
            FactoryTemplateCatalogPolicy.visible(rows, details: loaded, selectedSlug: selected).map(\.slug)
        }
        XCTAssertEqual(slugs(["a": a, "b": identical]), ["b"])
        XCTAssertEqual(slugs(["a": a, "b": identical], selected: "a"), ["a"])
        XCTAssertEqual(slugs(["a": a, "b": different]), ["a", "b"])
        XCTAssertEqual(slugs(["a": a, "b": script]), ["a", "b"])
        XCTAssertEqual(slugs(["a": a]), ["a", "b"])
    }

    func testKeepsWhitespaceWhileTyping() {
        XCTAssertEqual(WorkflowConfigInput.text("Проверить "), "Проверить ")
        XCTAssertEqual(WorkflowConfigInput.text("Первая строка\n"), "Первая строка\n")
        XCTAssertNil(WorkflowConfigInput.text(" \n"))
    }
}
