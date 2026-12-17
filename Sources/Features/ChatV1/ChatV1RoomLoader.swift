import SwiftUI

/// Комната чата по идентификатору — адресат маршрута `AppRoute.roleChat`.
/// Список отдаёт только id: маршрут обязан быть `Hashable` и не тащить
/// состав чата с собой.
///
/// Загружает модель комнаты для `ChatV1ChatScreen` из локального кеша или API.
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


/// Вход в точную комнату по доверенной конфигурации владельца.
/// Модель комнаты не берём из общей базы, адрес не берём из сообщения.
struct ChatV1ProtectedRoomLoader: View {
    let origin: BuzzPrivateOrigin

    private struct OpenSession {
        let id = UUID()
        let client: BuzzPrivateChatClient
        let chat: RoleChat
        let feed: LocalStore
        let expires: ContinuousClock.Instant
    }

    @Environment(\.scenePhase) private var scenePhase
    @State private var password = ""
    @State private var opened: OpenSession?
    @State private var opening: UUID?
    @State private var unlockTask: Task<Void, Never>?
    @State private var rightsMember: RoleChatMember?
    @State private var mayCreate = false
    @State private var failed = false
    private let api = APIClient()

    var body: some View {
        Group {
            if let opened, scenePhase == .active {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        Menu {
                            ForEach(opened.chat.members.filter { $0.id != opened.chat.createdBy }) { member in
                                Button(member.name) { rightsMember = member }
                            }
                        } label: {
                            Label("Права агентов", systemImage: "lock.shield")
                        }
                    }
                    .padding(.horizontal, TFSpacing.lg)
                    ChatV1ChatScreen(chat: opened.chat, unlockedBuzzClient: opened.client, privateFeed: opened.feed)
                        .id(opened.id)
                }
            } else {
                VStack(spacing: TFSpacing.md) {
                    Text("Закрытый чат").tfText(.body)
                    SecureField("Пароль владельца", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit { unlock(create: false) }
                    TFButton("Открыть", icon: "lock", isEnabled: opening == nil && !password.isEmpty) {
                        unlock(create: false)
                    }
                    if mayCreate {
                        TFButton("Создать закрытый чат", isEnabled: opening == nil && !password.isEmpty) {
                            unlock(create: true)
                        }
                    }
                    TFErrorBanner(failed ? "Не удалось открыть чат. Проверьте пароль и связь." : nil)
                }
                .padding(TFSpacing.lg)
            }
        }
        .tfScreenBackground()
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { close() }
        }
        .onDisappear(perform: close)
        .tfSheet(item: $rightsMember) { member in
            if let opened {
                ChatV1ProtectedRightsSheet(chatID: opened.chat.id, member: member, client: opened.client)
            }
        }
        .task(id: opened?.id) {
            guard let opened else { return }
            do { try await ContinuousClock().sleep(until: opened.expires) }
            catch { return }
            if self.opened?.id == opened.id { close() }
        }
    }

    private func unlock(create: Bool) {
        guard opening == nil, !password.isEmpty, scenePhase == .active, !create || mayCreate else { return }
        let id = UUID()
        let supplied = password
        password = ""
        failed = false
        opening = id
        unlockTask = Task { @MainActor in
            let client = BuzzPrivateChatClient(origin: origin)
            defer {
                if opening == id {
                    opening = nil
                    unlockTask = nil
                }
            }
            do {
                let room = try await api.discoverBuzzRoleChat(client, password: supplied, create: create)
                guard opening == id, !Task.isCancelled, scenePhase == .active else {
                    await client.lock()
                    return
                }
                opened = try OpenSession(client: client, chat: room.chat, feed: LocalStore.volatileChatFeed(), expires: room.expires)
            } catch {
                await client.lock()
                if opening == id, !Task.isCancelled {
                    if !create, error as? BuzzPrivateError == .refused(404) {
                        mayCreate = true
                        failed = false
                    } else { failed = true }
                }
            }
        }
    }

    private func close() {
        opening = nil
        unlockTask?.cancel()
        unlockTask = nil
        password = ""
        mayCreate = false
        rightsMember = nil
        failed = false
        let client = opened?.client
        opened = nil
        if let client { Task { await client.lock() } }
    }
}

private struct ChatV1ProtectedRightsSheet: View {
    let chatID: String
    let member: RoleChatMember
    let client: BuzzPrivateChatClient

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var rights: BuzzPrivateChatClient.MemberRights?
    @State private var busy = false
    @State private var error: String?
    @State private var request: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section(member.name) {
                    if let existing = rights {
                        HStack {
                            Text("Читать чат")
                            Spacer()
                            TFToggle(isOn: Binding(
                                get: { rights?.read ?? existing.read },
                                set: { rights?.read = $0 }
                            ))
                        }
                        HStack {
                            Text("Отвечать в чате")
                            Spacer()
                            TFToggle(isOn: Binding(
                                get: { rights?.write ?? existing.write },
                                set: { rights?.write = $0 }
                            ))
                        }
                    }
                    SecureField("Пароль TaskFlow", text: $password)
                        .textContentType(.password)
                    Button(rights == nil ? "Посмотреть права" : "Сохранить права") { submit() }
                        .disabled(busy || password.isEmpty)
                    TFErrorBanner(error)
                }
                .disabled(busy)
            }
            .navigationTitle("Права агента")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        }
        .onDisappear { request?.cancel(); password = "" }
    }

    private func submit() {
        guard !busy, !password.isEmpty, let token = KeychainService.shared.token else { return }
        let supplied = password
        let update = rights
        password = ""
        error = nil
        busy = true
        request = Task { @MainActor in
            defer { busy = false }
            do {
                let current = try await client.rights(chatID: chatID, bearer: token, memberID: member.id,
                                                      password: supplied, update: update)
                guard !Task.isCancelled else { return }
                rights = current
                if update != nil { dismiss() }
            } catch {
                if !Task.isCancelled { self.error = "Не удалось подтвердить права. Проверьте пароль и подключение." }
            }
        }
    }
}
