import SwiftUI

/// Единый вид статуса задачи: подпись, значок и цвет.
///
/// Один источник для списков, карточки задачи и строк агента. Канон (владелец
/// 11.12.2026, см. комментарии в `Color+Palette`): «в работе» — `tfTeal`,
/// «на проверке» — `tfBlue`, «заблокировано» — `tfOrange`, «выполнено» —
/// `tfGreen`. Расхождения прежних наборов (`tfGreen` у «в работе», `tfPurple`
/// у «на проверке») сведены сюда; новый словарь статусов не заводить.
public enum TFTaskStatus: String, CaseIterable, Sendable {
    case todo, inProgress, blocked, review, done

    /// Статус из состояния агента; завершённая задача важнее состояния.
    /// `nil` — у задачи нет статуса (открыта, ничего не выполняется).
    public init?(agentState: AgentState?, completed: Bool = false) {
        if completed {
            self = .done
            return
        }
        guard let state = agentState else { return nil }
        switch state {
        case .inProgress: self = .inProgress
        case .blocked: self = .blocked
        case .review: self = .review
        case .todo: self = .todo
        }
    }

    /// Подпись строки статуса (строчные, как в прежнем `TFAgentStateTag`).
    public var label: String {
        switch self {
        case .todo: "в очереди"
        case .inProgress: "в работе"
        case .blocked: "заблокировано"
        case .review: "на проверке"
        case .done: "выполнено"
        }
    }

    public var icon: String {
        switch self {
        case .todo: "clock.arrow.circlepath"
        case .inProgress: "play.circle.fill"
        case .blocked: "exclamationmark.triangle.fill"
        case .review: "eye.fill"
        case .done: "checkmark.circle.fill"
        }
    }

    public var color: Color {
        switch self {
        case .todo: .tfSub
        case .inProgress: .tfTeal
        case .blocked: .tfOrange
        case .review: .tfBlue
        case .done: .tfGreen
        }
    }
}

/// Подпись состояния задачи — один источник текста, значка и цвета для списков и
/// шапки карточки (владелец 07.10.2026: «одинаковый статус», образец — списки).
/// `stale` — агент взял работу и замолчал (`agent_stale`);
/// это тревога, а не обычный статус, поэтому `tfCoral`.
public enum TFAgentStateTag {
    public static func text(_ state: AgentState, stale: Bool) -> String {
        if state == .inProgress, stale {
            return "Агент пропал"
        }
        return TFTaskStatus(agentState: state)?.label ?? ""
    }

    public static func color(_ state: AgentState, stale: Bool) -> Color {
        if state == .inProgress, stale {
            return .tfCoral
        }
        return TFTaskStatus(agentState: state)?.color ?? .tfSub
    }

    public static func icon(_ state: AgentState, stale: Bool) -> String {
        if state == .inProgress, stale {
            return "exclamationmark.triangle.fill"
        }
        return TFTaskStatus(agentState: state)?.icon ?? "circle"
    }
}
