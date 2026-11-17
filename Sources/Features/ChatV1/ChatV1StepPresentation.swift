import NewChatCore

/// Состояние прежнего вида шага по каноническому блоку сервера.
enum ChatV1StepPresentation: String {
    case running, done, error

    static func resolve(state: String, blockStatus: MessageBlockStatusV1) -> Self {
        if blockStatus == .complete { return state == "error" ? .error : .done }
        return Self(rawValue: state) ?? .running
    }
}
