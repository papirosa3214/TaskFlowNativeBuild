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
            "Условие не выполнено: ответ «Нет»."
        )
    }

    func testConditionUsesRealArtifactRoutesRatherThanGenericSuccess() {
        let config: [String: JSONValue] = ["true_key": .string(" ready ")]
        XCTAssertEqual(FactoryConditionPresentation.branch(when: "on_artifact", artifactKey: "ready", config: config), .yes)
        XCTAssertEqual(FactoryConditionPresentation.branch(when: "on_artifact", artifactKey: "false", config: config), .no)
        XCTAssertEqual(FactoryConditionPresentation.branch(when: "on_success", artifactKey: nil, config: config), .either)
        XCTAssertEqual(FactoryConditionPresentation.branch(when: "on_artifact", artifactKey: "unrelated", config: config), .other)
        XCTAssertEqual(FactoryConditionPresentation.branch(when: "on_artifact", artifactKey: "false",
                                                            config: ["true_key": .string("false")]), .either)
    }

    func testConditionQuestionAndLegacyRunMessageAreReadable() {
        XCTAssertEqual(FactoryConditionPresentation.question(["path": .string("attachments.0")]),
                       "Есть хотя бы один файл?")
        XCTAssertEqual(FactoryNodeCardText.result(kind: .condition, output: .string("Условие exists: да (ветка true)")),
                       "Условие выполнено: ответ «Да».")
        XCTAssertNil(FactoryNodeCardText.result(kind: .condition, output: .string("другой технический текст")))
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

    func testWorkerRoleDoesNotChangeTheNodePolicy() {
        let config: [String: JSONValue] = [
            "instruction": .string("Инструкция узла"), "tools": .array([.string("read")]),
            "model_policy": .object(["model": .string("minimax/model"), "tier": .string("standard")])
        ]
        let selected = WorkflowConfigInput.settingWorkerRole(key: "developer", title: "Разработчик", in: config)
        XCTAssertEqual(selected["role_key"], .string("developer"))
        XCTAssertEqual(selected["role_title"], .string("Разработчик"))
        XCTAssertEqual(selected["instruction"], config["instruction"])
        XCTAssertEqual(selected["tools"], config["tools"])
        XCTAssertEqual(selected["model_policy"], config["model_policy"])
        XCTAssertEqual(WorkflowConfigInput.settingWorkerRole(key: nil, title: nil, in: selected), config)
    }

    func testWorkerModelOnlyChangesTheModelKey() {
        let config: [String: JSONValue] = [
            "role_key": .string("developer"),
            "model_policy": .object(["tier": .string("standard")])
        ]
        let selected = WorkflowConfigInput.settingWorkerModel("minimax/model", in: config)
        XCTAssertEqual(WorkflowConfigInput.workerModel(selected), "minimax/model")
        XCTAssertEqual(selected["role_key"], config["role_key"])
        XCTAssertEqual(WorkflowConfigInput.settingWorkerModel(nil, in: selected), config)
    }

    func testLegacySkillPromptIsSentAsInstruction() {
        let legacy: [String: JSONValue] = ["prompt": .string("Дополнение "), "skill_id": .string("example")]
        XCTAssertEqual(WorkflowConfigInput.skillSettingsForSave(legacy)["instruction"], .string("Дополнение "))
        XCTAssertNil(WorkflowConfigInput.skillSettingsForSave(legacy)["prompt"])
        let current: [String: JSONValue] = ["instruction": .string("Свежее"), "prompt": .string("Старое")]
        XCTAssertEqual(WorkflowConfigInput.skillSettingsForSave(current)["instruction"], .string("Свежее"))
    }

    func testTaskContextUsesServerDefaultAndPreservesExplicitSources() {
        XCTAssertEqual(WorkflowConfigInput.contextSources([:]), ["task", "artifacts"])
        XCTAssertEqual(WorkflowConfigInput.contextSources(["sources": .array([])]), ["task", "artifacts"])
        XCTAssertEqual(WorkflowConfigInput.contextSources(["sources": .array([.string("files")])]), ["files"])
    }

    func testKeepsWhitespaceWhileTyping() {
        XCTAssertEqual(WorkflowConfigInput.text("Проверить "), "Проверить ")
        XCTAssertEqual(WorkflowConfigInput.text("Первая строка\n"), "Первая строка\n")
        XCTAssertNil(WorkflowConfigInput.text(" \n"))
    }

    func testTriggerChoicesCarrySourceAndAvailability() {
        XCTAssertEqual(WorkflowConfigInput.triggerChoices.count, 13)
        XCTAssertEqual(WorkflowConfigInput.triggerChoice(nil),
                       WorkflowConfigInput.TriggerChoice(raw: "manual", label: "Ручной запуск", source: "TaskFlow", available: true))
        XCTAssertEqual(WorkflowConfigInput.triggerChoice("schedule").source, "n8n")
        XCTAssertEqual(WorkflowConfigInput.triggerChoice("chat.message").source, "TaskFlow")
        XCTAssertTrue(WorkflowConfigInput.triggerChoices.allSatisfy(\.available))
        XCTAssertEqual(WorkflowConfigInput.triggerChoice("unknown").raw, "manual")
    }

    func testTriggerFieldsAppearOnlyForSelectedLaunch() {
        XCTAssertTrue(WorkflowConfigInput.triggerFields(for: "manual").isEmpty)
        let schedule = WorkflowConfigInput.triggerFields(for: "schedule")
        XCTAssertEqual(schedule.map(\.label), ["Расписание", "Часовой пояс"])
        XCTAssertEqual(schedule[0].fixedOptions.first, "Каждые 5 минут")
        XCTAssertTrue(WorkflowConfigInput.triggerFields(for: "webhook").contains { $0.resource == "webhooks" })
        XCTAssertTrue(WorkflowConfigInput.triggerFields(for: "gmail").contains { $0.resource == "composio:gmail" })
        XCTAssertTrue(WorkflowConfigInput.triggerFields(for: "google_calendar").contains { $0.resource == "google_calendars" })
        XCTAssertTrue(WorkflowConfigInput.triggerFields(for: "email.received").contains { $0.resource == "mail_accounts" })
    }

    func testSwitchingTriggerDropsOnlyOtherTriggerFields() {
        let config: [String: JSONValue] = [
            "event": .string("schedule"),
            "schedule": .string("Каждый день в 09:00"),
            "timezone": .string("Europe/Moscow"),
            "webhook": .string("Любой входящий webhook"),
            "method": .string("POST"),
            "custom_note": .string("Сохранить"),
        ]
        let switched = WorkflowConfigInput.settingTrigger("webhook", in: config)
        XCTAssertEqual(switched["event"], .string("webhook"))
        XCTAssertNil(switched["schedule"])
        XCTAssertNil(switched["timezone"])
        XCTAssertNil(switched["webhook"])
        XCTAssertNil(switched["method"])
        XCTAssertEqual(switched["custom_note"], .string("Сохранить"))
    }

    func testSelectedConfigLabelPicksFixedOption() {
        let options: [(raw: String, label: String)] = [
            ("ls", "Список файлов"),
            ("cat", "Содержимое файла"),
            ("git status", "Статус git"),
        ]
        // пустой конфиг — ничего не выбрано
        XCTAssertEqual(
            WorkflowConfigInput.selectedConfigLabel(key: "builtin", options: options, config: [:]),
            "Не выбрано"
        )
        // пустая строка — тоже не выбрано
        XCTAssertEqual(
            WorkflowConfigInput.selectedConfigLabel(key: "builtin", options: options, config: ["builtin": .string("")]),
            "Не выбрано"
        )
        // известное raw-значение — читаемый label
        XCTAssertEqual(
            WorkflowConfigInput.selectedConfigLabel(key: "builtin", options: options, config: ["builtin": .string("ls")]),
            "Список файлов"
        )
        // неизвестное значение с сервера — показывается как есть, не теряется
        XCTAssertEqual(
            WorkflowConfigInput.selectedConfigLabel(key: "builtin", options: options, config: ["builtin": .string("custom.sh")]),
            "custom.sh"
        )
    }
}
