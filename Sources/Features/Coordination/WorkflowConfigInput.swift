import Foundation

enum WorkflowConfigInput {
    static func text(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : input
    }
}
