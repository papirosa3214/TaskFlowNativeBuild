import SwiftUI

/// Верхнее меню комнаты v1: «Новая сессия» и «Сжать сессию» — прежние два
/// действия комнаты (`RoleChatRoomScreen` :925-965, :2087-2138), потерянные при
/// переходе на v1 (`ARCHITECTURE-v1.md` §4.8).
///
/// Что здесь есть и чего нет:
/// - запросы те же, что у прежнего экрана: `APIClient.newRoleChatSession` и
///   `APIClient.compactRoleChatSession`, без новых операций. «Начать заново»,
///   привязки к задаче, полосы обсуждения и прочего здесь нет;
/// - запрос уходит **только по нажатию**: `nil` в `.task`, `.onAppear` и в
///   `init` сети не касается;
/// - в комнате с несколькими ролями действие раскрывается подменю выбора роли,
///   как у прежней комнаты. Молчаливого «первая роль» нет — прежний
///   `newSession()` брал `first` и был неправ;
/// - занятость и уведомление — состояние `ChatV1RoomSessionActions` (один
///   запрос за раз) и системный `alert`. Нижних шторок не заводится;
/// - личка без владельца только читается: то же правило
///   `ChatV1ComposerPolicy.isReadOnly`, что у композера, — мутаций в меню нет.
///
/// Лента после успеха **не наполняется вручную**: «Новая сессия» сервер сам
/// помечает строку `is_session_marker`, а строку базы пишет история. Маркер
/// из ответа клиента не создаётся — у него нет `blocks_v1`, и такая строка
/// затёрла бы настоящую (`ARCHITECTURE-v1.md` §4.3, §4.8).
struct ChatV1RoomSessionMenu: ViewModifier {
    let chat: RoleChat
    let currentUserID: String?
    /// Перечитать сырую историю: метка новой сессии приходит с сервера.
    let refreshHistory: () async -> Void
    /// Перечитать окно сессии: после сжатия меняются доступный контекст и
    /// модель.
    let refreshComposerControls: () async -> Void

    @State private var actions: ChatV1RoomSessionActions

    init(
        chat: RoleChat,
        currentUserID: String?,
        refreshHistory: @escaping () async -> Void,
        refreshComposerControls: @escaping () async -> Void
    ) {
        self.chat = chat
        self.currentUserID = currentUserID
        self.refreshHistory = refreshHistory
        self.refreshComposerControls = refreshComposerControls
        // Клиент и адрес комнаты фиксируются здесь; сети в этом нет — запрос
        // отправляется только из нажатия.
        let api = APIClient()
        let chatID = chat.id
        _actions = State(initialValue: ChatV1RoomSessionActions(
            newSession: { roleID in
                // Ответ (метка сессии) не разбирается: лента — из базы.
                _ = try await api.newRoleChatSession(chatID: chatID, roleID: roleID)
            },
            compact: { roleID in
                try await api.compactRoleChatSession(chatID: chatID, roleID: roleID)
            },
            refreshAfterNewSession: {
                await refreshHistory()
                await refreshComposerControls()
            },
            refreshAfterCompact: refreshComposerControls
        ))
    }

    func body(content: Content) -> some View {
        content
            // Прежнее прямое решение владельца: в комнате нижней панели нет
            // (`RoleChatRoomScreen` :779). Подключение живёт здесь, чтобы у
            // экрана осталась одна строка.
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                if !isReadOnlyDirectRoom, !roleMembers.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) { menu }
                }
            }
            .alert(noticeTitle, isPresented: noticePresented) {
                Button("Закрыть", role: .cancel) { actions.clearNotice() }
            } message: {
                Text(noticeMessage)
            }
    }

    // MARK: - Меню

    private var menu: some View {
        Menu {
            sessionItem(.newSession)
            sessionItem(.compact)
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Ещё")
    }

    /// Доступные действия и их подписи — дословно прежние.
    private enum Kind {
        case newSession
        case compact

        var title: String {
            switch self {
            case .newSession: "Новая сессия"
            case .compact: "Сжать сессию"
            }
        }

        var systemImage: String {
            switch self {
            case .newSession: "arrow.triangle.2.circlepath"
            case .compact: "arrow.down.right.and.arrow.up.left"
            }
        }

        func operation(for member: RoleChatMember) -> ChatV1RoomSessionOperation {
            switch self {
            case .newSession: .newSession(roleID: member.id, roleName: member.name)
            case .compact: .compact(roleID: member.id, roleName: member.name)
            }
        }
    }

    /// Одна роль — прямое нажатие; несколько — подменю выбора роли.
    @ViewBuilder
    private func sessionItem(_ kind: Kind) -> some View {
        if roleMembers.count > 1 {
            Menu {
                ForEach(roleMembers, id: \.id) { member in
                    Button(member.name) { request(kind, member) }
                        .disabled(actions.isRunning)
                }
            } label: {
                Label(kind.title, systemImage: kind.systemImage)
            }
        } else if let member = roleMembers.first {
            Button { request(kind, member) } label: {
                Label(kind.title, systemImage: kind.systemImage)
            }
            .disabled(actions.isRunning)
        }
    }

    /// Запрос уходит только по нажатию и только один: на висящем `await`
    /// второй не отправляется (`ChatV1RoomSessionActions.run`), здесь проверка
    /// лишь не заводит лишнюю задачу.
    private func request(_ kind: Kind, _ member: RoleChatMember) {
        guard !actions.isRunning else { return }
        let operation = kind.operation(for: member)
        Task { await actions.run(operation) }
    }

    // MARK: - Условия

    /// Действительные роли комнаты, кроме владельца: правило то же, что у
    /// состава комнаты (`RoleChat.composerRoleKeys`) и у окна композера
    /// (`ChatComposerControlsView`) — `roleKey`, `u-secretary` или `role_*`.
    /// Прежний фильтр `roleKey != nil` терял роль-секретаря: у неё `roleKey`
    /// пустой, и «Сжать сессию» для неё было недоступно.
    private var roleMembers: [RoleChatMember] {
        chat.others(excluding: currentUserID).filter {
            $0.roleKey != nil || $0.id == "u-secretary" || $0.id.hasPrefix("role_")
        }
    }

    /// Личка двух ролей без владельца — только чтение: то же правило, что у
    /// композера и прежней комнаты.
    private var isReadOnlyDirectRoom: Bool {
        ChatV1ComposerPolicy.isReadOnly(
            roomKind: chat.roomKind,
            memberIDs: chat.members.map(\.id),
            currentUserID: currentUserID)
    }

    // MARK: - Уведомление

    private var noticePresented: Binding<Bool> {
        Binding(
            get: { actions.errorText != nil || actions.successText != nil },
            set: { shown in if !shown { actions.clearNotice() } }
        )
    }

    private var noticeTitle: String {
        actions.errorText == nil ? "Готово" : "Не получилось"
    }

    private var noticeMessage: String {
        actions.errorText ?? actions.successText ?? ""
    }
}

extension View {
    /// Подключение меню действий сессии: одна строка на экране комнаты.
    func chatV1RoomSessionMenu(
        chat: RoleChat,
        currentUserID: String?,
        refreshHistory: @escaping () async -> Void,
        refreshComposerControls: @escaping () async -> Void
    ) -> some View {
        modifier(ChatV1RoomSessionMenu(
            chat: chat,
            currentUserID: currentUserID,
            refreshHistory: refreshHistory,
            refreshComposerControls: refreshComposerControls
        ))
    }
}
