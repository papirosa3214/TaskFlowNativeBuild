import Foundation

enum WorkflowConfigInput {
    static func conditionOperator(_ value: String?, isLoop: Bool) -> String {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return isLoop ? "" : "exists"
        }
        return value
    }

    static func includeTaskAttachments(_ value: Bool?) -> Bool {
        value ?? true
    }

    static let defaultContextSources = ["task", "artifacts"]

    static func contextSources(_ config: [String: JSONValue]) -> [String] {
        guard case .array(let values) = config["sources"] else { return defaultContextSources }
        let sources = values.compactMap { item -> String? in
            guard case .string(let value) = item else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return sources.isEmpty ? defaultContextSources : sources
    }

    static func skillSettingsForSave(_ config: [String: JSONValue]) -> [String: JSONValue] {
        var next = config
        if next["instruction"] == nil, case .string(let prompt) = next["prompt"], let instruction = text(prompt) {
            next["instruction"] = .string(instruction)
        }
        next["prompt"] = nil
        return next
    }

    static func workerModel(_ config: [String: JSONValue]) -> String? {
        guard case .object(let policy) = config["model_policy"],
              case .string(let model) = policy["model"] else { return nil }
        return text(model)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func settingWorkerModel(_ model: String?, in config: [String: JSONValue]) -> [String: JSONValue] {
        var next = config
        var policy: [String: JSONValue] = [:]
        if case .object(let saved) = config["model_policy"] { policy = saved }
        policy["model"] = model.map { .string($0) }
        next["model_policy"] = policy.isEmpty ? nil : .object(policy)
        return next
    }

    static func settingWorkerRole(
        key: String?, title: String?, in config: [String: JSONValue]
    ) -> [String: JSONValue] {
        var next = config
        next["role_key"] = key.map { .string($0) }
        next["role_title"] = key == nil ? nil : title.map { .string($0) }
        return next
    }

    static func text(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : input
    }
}

/// Readable text for the node sheet. Backend payload and settings stay intact.
enum FactoryNodeCardText {
    static func purpose(kind: FactoryNodeKind, config: [String: JSONValue]) -> String {
        switch kind {
        case .condition:
            let source = text(config["source"])
            let label: String
            if source == "artifacts" || source?.hasPrefix("artifacts.") == true {
                label = "Проверяет результаты предыдущих этапов."
            } else if source == nil || source == "input" || source?.hasPrefix("input.") == true {
                label = "Проверяет входные данные."
            } else {
                label = "Проверяет данные из настроенного источника."
            }
            return label + " Результат выбирает ветку «Да» или «Нет»."
        case .worker:
            return text(config["instruction"]) ?? text(config["prompt"]) ?? kind.nodeDescription
        case .skill:
            return text(config["prompt"]) ?? kind.nodeDescription
        case .text:
            return text(config["text"]) ?? kind.nodeDescription
        case .attachment:
            if case .bool(false) = config["include_task_attachments"] {
                return "Передаёт только отдельно указанные файлы и вложения. Вложения задачи не используются."
            }
            return "Передаёт вложения задачи следующим шагам."
        case .loop:
            if case .number(let count) = config["max_iterations"],
               count.isFinite, count >= 1, count <= 10_000 {
                return "Повторяет скрипт до \(Int(count)) раз. Условие может завершить повторы раньше."
            }
            return kind.nodeDescription
        default:
            return kind.nodeDescription
        }
    }

    static func result(kind: FactoryNodeKind, output: JSONValue) -> String? {
        if case .object(let data) = output {
            if kind == .condition, case .bool(let value) = data["result"] {
                return value ? "Условие выполнено: ветка «Да»." : "Условие не выполнено: ветка «Нет»."
            }
            for key in ["summary", "message", "text"] {
                if let value = text(data[key]) { return String(value.prefix(280)) }
            }
            return nil
        }
        return text(output).map { String($0.prefix(280)) }
    }

    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let value) = value else { return nil }
        return WorkflowConfigInput.text(value)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
