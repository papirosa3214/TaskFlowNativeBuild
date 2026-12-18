import Foundation

/// Ход роли в комнате для строки списка (владелец 27.10.2026): идёт сейчас или нет.
/// Сама панель `ChatRoomsSnapshot` снята вместе со старым `/api/chats/rooms`;
/// поле `turn` у `RoleChat` ещё читается из кэша/ответов.
public struct RoomTurn: Decodable, Sendable, Equatable {
    public let running: Bool
    /// Подтверждённая сервером стадия, отдельно от признака активного хода.
    public let status: String?

    public init(running: Bool, status: String? = nil) {
        self.running = running
        self.status = status
    }

    enum CodingKeys: String, CodingKey { case running, status }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        status = try c.decodeIfPresent(String.self, forKey: .status)
    }
}
