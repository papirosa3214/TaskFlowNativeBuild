import Foundation

/// «Начать заново» (владелец 15.11.2026): кого пригласить в свежую комнату.
/// Чистая функция без зависимостей — чтобы её можно было проверить точечным
/// unit-тестом без симулятора (`Tools/test_role_chat_start_anew.py`).
public enum RoleChatStartAnew {
    /// Участники-роли без владельца, в порядке объявления.
    public static func memberIDs(
        members: [(id: String, roleKey: String?)],
        excluding ownerID: String?
    ) -> [String] {
        members
            .filter { $0.id != ownerID }
            .filter { $0.roleKey?.isEmpty == false }
            .map(\.id)
    }
}
