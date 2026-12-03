import Foundation

struct ChatV1ThreadActions {
    enum Operation: Equatable {
        case newThread(memberIDs: [String])
        case fork(messageID: String)
        case rename(title: String)
        case archive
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
