import Foundation

/// A server-owned goal. Its source text is not rewritten or derived from the plan.
struct ChatGoal: Decodable, Equatable, Sendable {
    enum Status: String, CaseIterable, Decodable, Sendable {
        case active, waiting, completed, blocked, paused

        var canResume: Bool { self == .paused || self == .blocked }
        var canDismiss: Bool { canResume || self == .completed }

        var title: String {
            switch self {
            case .active: "В работе"
            case .waiting: "Ожидает"
            case .completed: "Выполнена"
            case .blocked: "Заблокирована"
            case .paused: "На паузе"
            }
        }
    }

    let id: String
    let text: String
    let status: Status
    let phase: String?
    let criterion: String?
    let detail: String?
    let updatedAt: String

    private enum CodingKeys: String, CodingKey {
        case id, text, status, phase, criterion, detail
        case updatedAt = "updated_at"
    }

    var managedMode: RoleChatWorkMode? {
        guard status == .active || status == .waiting, let phase,
              let mode = RoleChatWorkMode(rawValue: phase), mode != .goal else { return nil }
        return mode
    }

    var statusTitle: String {
        guard let managedMode else { return status.title }
        return status == .waiting ? managedMode.title + " · ожидает" : managedMode.title
    }

    func confirmsSend(messageID: String, queued: Bool) -> Bool {
        !queued && id == messageID && status == .active
    }
}

struct ChatGoalEnvelope: Decodable {
    let goal: ChatGoal?
}
