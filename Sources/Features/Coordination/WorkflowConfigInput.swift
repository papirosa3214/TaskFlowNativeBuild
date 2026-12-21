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

    static func text(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : input
    }
}
