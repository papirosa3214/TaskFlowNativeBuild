import Foundation

enum ChatV1ThreadDestination: Equatable {
    case chat(String), note(String), task(String)
}

struct ChatV1ThreadActions {
    private var pendingNavigation: ChatV1ThreadDestination?
    mutating func prepareNavigation(_ destination: ChatV1ThreadDestination) -> Bool {
        guard pendingNavigation == nil else { return false }
        pendingNavigation = destination
        return true
    }
    mutating func takeNavigationAfterDismiss() -> ChatV1ThreadDestination? {
        defer { pendingNavigation = nil }
        return pendingNavigation
    }

    enum Operation: Equatable {
        case newThread(memberIDs: [String])
        case fork(messageID: String)
        case rename(title: String)
        case archive
        case purge
    }

    private(set) var pending: Operation?

    /// Одна мутация за раз: пока предыдущая не завершена, второе действие не
    /// начинается и  не подменяется (Task 2 плана композера).
    mutating func begin(_ operation: Operation) -> Bool {
        guard pending == nil else { return false }
        pending = operation
        return true
    }

    mutating func finish() {
        pending = nil
    }
}
