import SwiftUI

/// Комната чата по идентификатору — адресат маршрута `AppRoute.roleChat`.
/// Список отдаёт только id: маршрут обязан быть `Hashable` и не тащить
/// состав чата с собой.
///
/// Загружает модель комнаты для `ChatV1ChatScreen`. Маршрут не создаёт
/// `RoleChatRoomScreen`; модели и компоненты ролей используются отдельно.
struct ChatV1RoomLoader: View {
    let chatID: String
    @State private var chat: RoleChat?
    @State private var failed = false
    private let api = APIClient()

    var body: some View {
        Group {
            if let chat {
                ChatV1ChatScreen(chat: chat)
            } else if failed {
                TFEmptyState(
                    icon: "bubble.left",
                    text: "Чат не открылся",
                    description: "Проверьте связь и зайдите ещё раз.",
                    actionTitle: "Повторить",
                    action: { failed = false; Task { await load() } }
                )
            } else {
                TFLoading(.block)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tfScreenBackground()
        .task { await load() }
    }

    /// Чат из локальной базы открывается сразу и без сети: экран чата сам
    /// перечитывает его с сервера. Сеть нужна, только если чата в базе нет.
    private func load() async {
        if let local = try? LocalStore.shared.chat(id: chatID) {
            chat = local
            return
        }
        do { chat = try await api.roleChat(id: chatID) }
        catch { failed = true }
    }
}
