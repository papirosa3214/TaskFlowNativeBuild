import Foundation

/// Экран — лишь представление звонка. Свернуть не означает завершить.
struct SecretaryVoicePresentation: Equatable {
    private(set) var chatID: String?
    private(set) var isExpanded = false

    var isActive: Bool { chatID != nil }

    /// true только для нового подключения. Повторный вход раскрывает текущий звонок.
    mutating func begin(chatID: String) -> Bool {
        isExpanded = true
        guard self.chatID == nil else { return false }
        self.chatID = chatID
        return true
    }

    @discardableResult
    mutating func minimize() -> Bool {
        guard isActive, isExpanded else { return false }
        isExpanded = false
        return true
    }

    @discardableResult
    mutating func expand() -> Bool {
        guard isActive, !isExpanded else { return false }
        isExpanded = true
        return true
    }
    mutating func end() { chatID = nil; isExpanded = false }
}

/// Only states driven by the existing voice connection callbacks (no simulated meter/status).
enum SecretaryVoiceState: Equatable {
    case connecting
    case reconnecting
    case listening
    case thinking
    case speaking
    case failed(String)

    var isConnecting: Bool { self == .connecting || self == .reconnecting }

    var statusLabel: String {
        switch self {
        case .connecting: "Подключение"
        case .reconnecting: "Переподключение"
        case .listening: "Слушает"
        case .thinking: "Думает"
        case .speaking: "Говорит"
        case .failed: "Соединение прервано"
        }
    }
}
