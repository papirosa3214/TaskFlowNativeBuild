import Foundation

/// Чем отфильтрован список задач проекта (меню «⋯» в шапке, владелец 06.10.2026).
///
/// Закрытые (выполненные) карточки из живых списков убраны (владелец
/// 01.11.2026: «в архив уходят отменённые и выполненные… из всех остальных
/// списков убрать»), поэтому пунктов «Выполненные» и «Все, включая
/// выполненные» в меню больше нет — закрытые лежат в архиве.
enum ProjectTaskFilter: String, CaseIterable, Identifiable {
    case open, all, working, review, stuck, waiting, blocked, agentLost
    var id: String { rawValue }
    var title: String {
        switch self {
        case .open: "Открытые"
        case .all: "Все"
        case .waiting: "Ожидающие запуска"
        case .blocked: "Заблокированы"
        case .working: "В работе"
        case .agentLost: "Агент пропал"
        case .review: "На проверке"
        case .stuck: "Застряли или ждут"
        }
    }
    var icon: String {
        switch self {
        case .open: "circle.dashed"
        case .all: "list.bullet"
        case .waiting: "clock"
        case .blocked: "exclamationmark.triangle"
        case .working: "hammer"
        case .agentLost: "antenna.radiowaves.left.and.right.slash"
        case .review: "eye"
        case .stuck: "exclamationmark.triangle"
        }
    }
    /// Колонки и фильтр используют один и тот же разрез живых карточек.
    static let kanbanColumns: [Self] = [.waiting, .working, .review, .blocked, .agentLost]
    static let allTasksCases: [Self] = [.open] + kanbanColumns

    /// В старых проектных списках пропавший агент остаётся в их счётчике «В работе».
    func matchesInProject(_ task: ApiTask) -> Bool {
        matches(task) || (self == .working && Self.agentLost.matches(task))
    }

    /// Сама задача подходит под фильтр.
    func matches(_ task: ApiTask) -> Bool {
        switch self {
        case .waiting: TaskVisibility.isLive(task) && (task.listAgentState == nil || task.listAgentState == .todo)
        case .blocked: TaskVisibility.isLive(task) && task.listAgentState == .blocked
        case .open: TaskVisibility.isLive(task)
        case .all: TaskVisibility.isLive(task)
        case .working: TaskVisibility.isLive(task) && task.listAgentState == .inProgress && task.agentStale != true
        case .agentLost: TaskVisibility.isLive(task) && task.listAgentState == .inProgress && task.agentStale == true
        case .review: TaskVisibility.isLive(task) && task.listAgentState == .review
        case .stuck: TaskVisibility.isLive(task) && (task.listAgentState == .blocked || task.listAgentState == .todo)
        }
    }
}
