import Foundation

/// Содержимое окна сессии: вложения и режимы работы — блоками, а не строками
/// списка (владелец 29.10.2026: «не обязательно все списком этим делать…
/// можно же сделать именно карточки, такие же самые… фото, файл, камера в
/// самом начале сделано прикольно»).
public enum ChatSessionAttachment: String, CaseIterable, Identifiable, Sendable {
    case photo
    case file
    case camera

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .photo: "Фото"
        case .file: "Файл"
        case .camera: "Камера"
        }
    }

    public var symbol: String {
        switch self {
        case .photo: "photo.on.rectangle"
        case .file: "doc"
        case .camera: "camera"
        }
    }
}

/// Режимы работы в окне сессии.
public enum ChatSessionWorkModePolicy {
    /// Режимы окна сессии (владелец 07.11.2026): исследование скрыто.
    public static let allModes: [RoleChatWorkMode] = [.work, .plan, .goal]

    public static func visibleSelection(_ mode: RoleChatWorkMode) -> RoleChatWorkMode {
        allModes.contains(mode) ? mode : .work
    }

    /// Глубокое исследование сервер принимает только в чате с Исследователем
    /// или с Помощником владельца (`routes/chats.ts`).
    public static func allowsResearch(roles: [String]) -> Bool {
        roles.contains("researcher") || roles.contains("secretary")
    }
}
