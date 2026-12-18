import SwiftUI
import NewChatCore
import AVFoundation
import UniformTypeIdentifiers
import PhotosUI
import UIKit
import QuickLook

/// Личные и групповые чаты живут отдельно от старого окна постановки задач.
///
/// Вид списка — по образцу Microsoft Teams (владелец 21.09.2026, LOCK-195):
/// аватар слева, имя, превью последнего сообщения, справа время и бейдж
/// непрочитанных, строки во всю ширину — без карточек и шевронов. Фон и
/// шапку экрана правка НЕ трогает: владелец прямо сказал «фон не трогай».
///
/// Отдельным блоком над списком — «Помощник владельца»: это прежний owner-канал
/// (надиктовка → карточка), но в списке он выглядит как обычный собеседник.
/// Владелец 21.09.2026: «сделай его просто как отдельный вид участника», без
/// подписей-подсказок.
/// Аватар роли стоит слева у строки её чата. В корне раздела над панелью разделов —
/// ряд ролей, как истории в Telegram (`ChatStoriesHeader.swift`, владелец 12.11.2026).
struct RoleChatsScreen: View {
    /// Экран, открытый переходом: у него системный возврат и своя область
    /// (роль или групповые чаты), корень раздела внутри него не живёт.
    private let openedScope: RoleSessionScope?

    init(openedScope: RoleSessionScope? = nil) {
        self.openedScope = openedScope
        _selectedScopeRaw = State(initialValue: openedScope?.stored ?? Self.ChatHomeScopeKey)
    }

    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chats: [RoleChat] = []
    /// Панель «Комнаты» (владелец 21.10.2026): Общая, личные комнаты ролей и
    /// их лички. Раньше личный чат с Помощником стоял отдельным блоком над
    /// списком — теперь он в панели вместе с остальными ролями.
    @State private var rooms: ChatRoomsSnapshot?
    /// Что выбрано на панели: роль или групповые чаты (владелец 05.11.2026).
    /// По умолчанию — Помощник, с которым идёт основная работа.
    @State private var selectedScopeRaw = ChatHomeScopeKey
    /// Раскладка корня раздела: список всех комнат, а не сразу чья-то роль.
    private static let ChatHomeScopeKey = "all"
    /// Ключ держателя скрытия нижней панели для этого экрана.
    private static let tabBarHoldKey = "chats.section"
    private var selectedScope: RoleSessionScope { RoleSessionScope(stored: selectedScopeRaw) }
    @AppStorage("chats.showClosed") private var showsClosed = false
    @State private var listRequestVersion = 0
    @State private var sectionRequestVersion = 0
    /// Экран уже показывался: следующий `onAppear` — возврат из комнаты.
    @State private var hasAppeared = false
    @State private var isListVisible = false
    @State private var catalogRefreshTask: Task<Void, Never>?
    @State private var catalogRefreshIncludesSections = false
    @State private var isLoading = true
    @State private var errorMessage: String?
    @Environment(\.openRoute) private var openRoute
    @Environment(\.dismiss) private var dismiss
    /// Чат, выбранный для окончательного удаления: ждёт подтверждения,
    /// потому что вернуть его уже будет нельзя.
    @State private var pendingPurge: RoleChat?
    /// Создание чата с ролью — шторка «Новый чат» режима ролей: одна роль
    /// даёт личную комнату, несколько — групповую (прежняя логика, владелец
    /// 14.11.2026).
    @State private var showingCreate = false
    @State private var showingProtectedChat = false
    @State private var createdGroupID: String?
    /// Свёрнутые папки проектов в каталоге «Групповые чаты»: свернул — комнаты
    /// задач этого проекта убраны, развернул — снова видны.
    @State private var openProjects: Set<String> = []
    /// Поиск по всем чатам: пилюля разделов в корне, системное поле в каталоге групп.
    @State private var query = ""
    @State private var hits: [ChatSearchHit] = []
    @State private var isSearching = false
    /// Ряд ролей над панелью разделов: где сейчас лента (кадры полёта кружков) и
    /// положение прокрутки, которым ряд прячут под шапку и раскрывают.
    @State private var storiesMotion = ChatStoriesMotion()
    @State private var storiesScroll = ScrollPosition(edge: .top)
    @AppStorage("chats.storiesExpanded") private var storiesExpanded = false
    @AppStorage("chats.storyOrder") private var storyOrder = ""
    @State private var showingStoryOrder = false
    /// Нижний отступ короткого списка: дотягивает ленту до «видимая часть плюс
    /// ряд». Иначе при двух сессиях ленте не на что прокрутиться, ряд не
    /// прячется под шапку и висит раскрытым (владелец 12.11.2026: «в обычном
    /// состоянии аватарки должны быть в углу»). Ни `frame(minHeight:)`, ни
    /// пустая вставка в конце размер прокрутки не меняли — проверено журналом;
    /// `contentMargins` прокрутка учитывает.
    @State private var storiesFiller: CGFloat = 0
    @State private var chatSections: [ChatSection] = []
    @AppStorage("chats.section") private var selectedChatSection = ""
    @AppStorage("chats.hiddenSections") private var hiddenChatSectionsRaw = ""
    @AppStorage("chats.rolesHidingSectionChats") private var rolesHidingSectionChatsRaw = ""
    @State private var editingChatSection: ChatSection?
    @State private var showingChatSectionEditor = false
    /// Чат, у которого меняют название.
    @State private var renameTarget: RoleChat?
    @State private var renameText = ""
    /// Внешний агент, которому с телефона ставят своё фото. Кружок в списке,
    /// не путь через «Команду».
    @State private var avatarRoleID: String?
    /// Смена фото должна перерисовать кружок: кадрирование лежит в
    /// UserDefaults и само экран не обновляет.
    @State private var avatarEpoch = 0
    /// Закреплённые чаты — через запятую (владелец 08.11.2026).
    @AppStorage("chats.pinned") private var pinnedRaw = ""
    @Environment(RealtimeClient.self) private var realtime
    @State private var realtimeObserver = RealtimeObserverSlot<UUID>()
    private let api = APIClient()


    /// Список — сессии выбранного на панели пункта, ветки деревом под своей
    /// сессией. Лички ролей показаны отдельно, под сессиями роли.
    private var visibleRows: [(row: RoleSessionRow, chat: RoleChat)] {
        sessionRows(for: selectedScope)
    }

    private var listChats: [RoleChat] {
        showsClosed ? chats : chats.filter { !$0.isFinishedTransientCall }
    }

    private var sectionVisibility: ChatSectionVisibility {
        ChatSectionVisibility(
            hiddenTabs: ChatSectionVisibility.decodeIDs(hiddenChatSectionsRaw),
            rolesHidingSectionChats: ChatSectionVisibility.decodeIDs(rolesHidingSectionChatsRaw)
        )
    }

    private var roleFilterID: String? {
        guard !isHome, case .role(let id) = selectedScope else { return nil }
        return id
    }

    private func excludedChatIDs(for scope: RoleSessionScope) -> Set<String> {
        guard case .role(let id) = scope, id != Self.ChatHomeScopeKey else { return [] }
        return sectionVisibility.excludedChatIDs(forRole: id, sections: chatSections)
    }

    private func setSectionHidden(_ section: ChatSection, hidden: Bool) {
        var ids = sectionVisibility.hiddenTabs
        if hidden {
            ids.insert(section.id)
            if selectedChatSection == section.id { selectedChatSection = "" }
        } else {
            ids.remove(section.id)
        }
        hiddenChatSectionsRaw = ChatSectionVisibility.encodeIDs(ids)
    }

    private func sessionRows(for scope: RoleSessionScope) -> [(row: RoleSessionRow, chat: RoleChat)] {
        guard isOwner else {
            return listChats.filter { !$0.isPermanentRoom }.map { (RoleSessionRow(id: $0.id, lines: []), $0) }
        }
        let byID = Dictionary(listChats.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return RoleSessionList.rows(candidates, scope: scope, excluding: excludedChatIDs(for: scope)).compactMap { row in
            byID[row.id].map { (row, $0) }
        }
    }

    /// Разделение владельца 14.11: страница комнат существует только в режиме ролей.
    private var rolePersonalChatID: String? {
        guard !isHome, case .role(let id) = selectedScope else { return nil }
        return rooms?.role(id)?.personalChatID
    }

    @ViewBuilder
    private var rolePage: some View {
        let personalID = rolePersonalChatID
        if let personalID, !excludedChatIDs(for: selectedScope).contains(personalID) {
            // Тред роли: одна сессия на тред, переключать нечего (владелец 06.12.2026).
            homeHeader("Тред")
            if let personal = chats.first(where: { $0.id == personalID }) {
                sessionLink(personal, isBranch: false)
            } else {
                NavigationLink("Открыть тред", value: AppRoute.roleChat(id: personalID))
                    .padding(TFSpacing.screenHorizontal)
            }
        }
        // По уточнению владельца: задачи не являются каталогом чата.
        // Работа в слоте и обсуждение результата остаются в карточке.
        let otherRows = visibleRows.filter {
            $0.chat.id != personalID && $0.chat.taskID == nil && $0.chat.roomKind != "task"
        }
        if !otherRows.isEmpty {
            homeHeader("Другие разговоры")
            sessionList(otherRows)
        }
        colleaguesSection
    }

    /// Переписка выбранной роли с коллегами. Показывается и на странице роли,
    /// и в прежнем списке: это свободные разговоры, а не комнаты задач
    /// (уточнение владельца 14.11.2026).
    @ViewBuilder
    private var colleaguesSection: some View {
        if !selectedRoleDMs.isEmpty {
            Text("Переписка с коллегами")
                .tfText(.meta)
                .foregroundStyle(Color.tfDim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.top, TFSpacing.lg)
                .padding(.bottom, TFSpacing.xs)
                .accessibilityAddTraits(.isHeader)
            ForEach(selectedRoleDMs) { dm in
                if let chat = chats.first(where: { $0.id == dm.chatID }) {
                    colleagueLink(dm).contextMenu { if isOwner { purgeButton(chat) } }
                } else {
                    colleagueLink(dm)
                }
            }
        }
    }

    private func colleagueLink(_ dm: ChatRoomsSnapshot.DirectRoom) -> some View {
        NavigationLink(value: AppRoute.roleChat(id: dm.chatID)) {
            ChatListRow(title: rooms?.role(dm.peerID)?.name ?? "Роль",
                        preview: dmPreview(dm.lastMessage),
                        time: ChatListTime.label(dm.lastMessage?.createdAt),
                        unread: 0, turn: dm.turn,
                        member: rooms?.role(dm.peerID)?.member)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chats.room.\(dm.chatID)")
    }

    /// Помощник — это сам чат, а не одна из ролей: корень вкладки — его
    /// сессии (владелец 12.11.2026).
    private static let assistantID = "u-secretary"
    @State private var pureThreads: [PureThread] = []
    @State private var isCreatingPureThread = false

    private var showsPureThreads: Bool {
        isOwner && (isHome || selectedScope == .role(Self.assistantID))
    }

    /// Что список знает о каждом чате для раскладки по спискам.
    private var candidates: [RoleSessionCandidate] {
        let ownerID = session.currentUser?.id
        return listChats.map {
            RoleSessionCandidate(id: $0.id, kind: $0.kind, roomKind: $0.roomKind, parentChatID: $0.parentChatID,
                                 projectID: $0.projectID, otherMemberIDs: $0.others(excluding: ownerID).map(\.id),
                                 lastActivity: $0.lastMessage?.createdAt, branchOfChatID: $0.branchOfChatID,
                                 folder: $0.projectName, subagentRoleID: $0.effectiveCallRoleID)
        }
    }

    /// Только свободные групповые разговоры. По уточнению владельца 14.11.2026
    /// задачи обсуждаются в ленте карточки и не входят в каталог чатов.
    private var groupSections: [RoleSessionGroup] {
        RoleSessionList.groups(candidates.filter { candidate in
            !chats.contains { $0.id == candidate.id && ($0.taskID != nil || $0.roomKind == "task") }
        }, scope: .groups)
    }
    /// Переписка выбранной роли с коллегами: открывается только на чтение.
    private var selectedRoleDMs: [ChatRoomsSnapshot.DirectRoom] {
        guard isOwner, case .role(let id) = selectedScope else { return [] }
        let excluded = excludedChatIDs(for: selectedScope)
        return (rooms?.role(id)?.dms ?? []).filter { !excluded.contains($0.chatID) }
    }
    private var headerTitle: String {
        guard isOwner else { return "Чаты" }
        if isHome { return "Чаты" }
        switch selectedScope {
        case .groups: return "Групповые чаты"
        case .role(let id): return rooms?.role(id)?.name ?? "Чаты"
        }
    }
    private var isOwner: Bool { session.currentUser?.role == .owner }

    /// Задаётся только сборкой, не ссылкой из переписки или внешним URL.
    private var protectedChatOrigin: BuzzPrivateOrigin? {
        guard isOwner,
              let value = Bundle.main.object(forInfoDictionaryKey: "TaskFlowBuzzOwnerOrigin") as? String,
              let url = URL(string: value) else { return nil }
        return try? BuzzPrivateOrigin(url)
    }

    var body: some View {
        chatScroll
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .modifier(ChatsSystemSearch(enabled: openedScope == .groups, text: $query))
            .tint(Color.tfText)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ChatStoriesTitle(title: headerTitle, stories: storiesActive ? stories : [],
                                     motion: storiesMotion, onTapStack: revealStories, caps: isHome || !isOwner)
                }
                // Корень раздела больше не рисует свою кнопку «Обзор»
                // (владелец 07.12.2026: она задвоилась с системной стрелкой
                // и перекрывала кружки ролей). Возврат — системная стрелка
                // стека «Обзора»; стопка занимает место рядом с названием.
                if isOwner, !isHome, openedScope == nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { selectHome() } label: {
                            Label("Чаты", systemImage: "chevron.left")
                                .labelStyle(.titleAndIcon)
                        }
                        .accessibilityLabel("Все чаты")
                        .accessibilityIdentifier("chats.backHome")
                    }
                }
                if isOwner, !isHome {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { startNewSession() } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Новая сессия")
                            .accessibilityIdentifier("chats.newSession")
                    }
                }
                if isOwner, isHome {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await startPureThread() } } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("Новый чат")
                        .accessibilityIdentifier("chats.newAssistantChat")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if isHome, protectedChatOrigin != nil {
                            Button { showingProtectedChat = true } label: {
                                Label("Закрытый чат", systemImage: "lock")
                            }
                        }
                        if isOwner, isHome {
                            Button { showingCreate = true } label: {
                                Label("Новая группа", systemImage: "person.2")
                            }
                            .accessibilityIdentifier("chats.menu.newGroup")
                            if stories.count > 1 {
                                Button { showingStoryOrder = true } label: {
                                    Label("Порядок аватарок", systemImage: "arrow.up.arrow.down")
                                }
                                .accessibilityIdentifier("chats.menu.storyOrder")
                            }
                        }
                        if rolePersonalChatID != nil, case .role(let id) = selectedScope,
                           let key = rooms?.role(id)?.roleKey {
                            Button { openRoute?(.agentProfile(id: key)) } label: {
                                Label("Профиль", systemImage: "person.crop.circle")
                            }
                            .accessibilityIdentifier("chats.rolePage.profile")
                        }
                        Button {
                            openRoute?(.chatArchive)
                        } label: {
                            Label("Архивные", systemImage: "archivebox")
                        }
                        .accessibilityIdentifier("chats.menu.archive")
                        if isOwner {
                            if let roleID = roleFilterID {
                                let hidesSectionChats = sectionVisibility.rolesHidingSectionChats.contains(roleID)
                                Button {
                                    var hidden = sectionVisibility.rolesHidingSectionChats
                                    if hidesSectionChats { hidden.remove(roleID) } else { hidden.insert(roleID) }
                                    rolesHidingSectionChatsRaw = ChatSectionVisibility.encodeIDs(hidden)
                                } label: {
                                    Label(hidesSectionChats ? "Показать чаты из разделов" : "Скрыть чаты из разделов",
                                          systemImage: hidesSectionChats ? "eye" : "eye.slash")
                                }
                                .accessibilityIdentifier("chats.role.sectionVisibility")
                            }
                            Menu {
                                Button { editSection(nil) } label: { Label("Новый раздел", systemImage: "folder.badge.plus") }
                                ForEach(chatSections) { section in
                                    Button(section.name) { editSection(section) }
                                }
                                let hidden = chatSections.filter { sectionVisibility.hiddenTabs.contains($0.id) }
                                if !hidden.isEmpty {
                                    Menu {
                                        ForEach(hidden) { section in
                                            Button(section.name) { setSectionHidden(section, hidden: false) }
                                        }
                                    } label: { Label("Показать скрытый раздел", systemImage: "eye") }
                                }
                            } label: { Label("Разделы чата", systemImage: "folder") }
                        }
                        if let candidates = rooms?.externalCandidates, !candidates.isEmpty {
                            // Внешние агенты — без постоянной комнаты, пока владелец
                            // сам её не заведёт (21.10.2026).
                            Menu {
                                ForEach(candidates) { agent in
                                    Button(agent.name) { Task { await openExternalRoom(agent) } }
                                }
                            } label: { Label("Комната внешнего агента", systemImage: "person.crop.circle.badge.plus") }
                            .accessibilityIdentifier("chats.menu.externalRoom")
                        }
                    } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("Меню чатов")
                        .accessibilityIdentifier("chats.menu")
                        .hintAnchor(isOwner ? HintAnchorID.chatSections : "")
                }
            }
            .task(id: query) { await runSearch() }
            .tfSheet(isPresented: $showingProtectedChat) {
                if let origin = protectedChatOrigin {
                    ChatV1ProtectedRoomLoader(origin: origin).tfChatTypography()
                }
            }
            .tfSheet(isPresented: $showingChatSectionEditor) { chatSectionEditor }
            .tfSheet(isPresented: $showingCreate, onDismiss: {
                guard let id = createdGroupID else { return }
                createdGroupID = nil
                openRoute?(.roleChat(id: id))
                Task { await load() }
            }) {
                CreateRoleChatScreen { createdGroupID = $0.id }
            }
            .tfSheet(isPresented: $showingStoryOrder) {
                ChatStoriesOrderSheet(stories: stories, isManual: !storyOrder.isEmpty) { order in
                    storyOrder = order.joined(separator: ",")
                }
            }
            .tfSheet(item: avatarEdit, onDismiss: { avatarEpoch += 1 }) { box in
                if let role = rooms?.role(box.id) {
                    let key = role.roleKey ?? RoleAvatarAsset.role(forUserID: role.id) ?? role.id
                    AvatarCropEditor(role: key,
                                     roleTitle: role.name,
                                     imageAsset: RoleAvatarAsset.imageName(for: key),
                                     accountID: role.id)
                }
            }
            .alert("Название чата", isPresented: renamePresented) {
                TextField("Название", text: $renameText)
                Button("Сохранить") { Task { await applyRename() } }
                Button("Отмена", role: .cancel) { renameTarget = nil }
            }
            .task { await load() }
            .task(id: showsPureThreads) { await loadPureThreads() }
            .refreshable {
                async let rooms: Void = load()
                await loadPureThreads()
                await rooms
            }
            // Внутри раздела нижней панели нет — только на главных экранах
            // (владелец 08.11.2026).
            .onChange(of: selectedScopeRaw, initial: true) { _, raw in
                if raw == Self.ChatHomeScopeKey {
                    ChatSectionState.shared.release(Self.tabBarHoldKey)
                } else {
                    ChatSectionState.shared.hold(Self.tabBarHoldKey)
                }
            }
            .onDisappear {
                isListVisible = false
                catalogRefreshTask?.cancel()
                catalogRefreshTask = nil
                catalogRefreshIncludesSections = false
                storiesMotion.isTracking = false
                storiesMotion.remembersCurrentDrag = false
                storiesMotion.dragStart = nil
                storiesMotion.dragRelease = nil
                ChatSectionState.shared.release(Self.tabBarHoldKey)
            }
            // Возврат из комнаты: бейдж непрочитанных считается на сервере от
            // отметки прочтения, а отпечаток списка от неё не зависит — с 304
            // локальная база вернула бы старый счётчик (владелец 08.11.2026:
            // «семёрка продолжает висеть»). Поэтому возврат — полное чтение.
            .onAppear {
                isListVisible = true
                guard hasAppeared else { hasAppeared = true; return }
                Task { try? await refreshList(forceFull: true) }
            }
            // Живое обновление (владелец 22.09.2026: «чтобы не выходить и не
            // заходить заново»): пока список открыт, слушаем общий сокет и на новое
            // сообщение тихо перечитываем превью и непрочитанные.
            .task {
                guard !Task.isCancelled else { return }
                realtimeObserver.replace(add: {
                    realtime.addObserver { event in
                        guard isListVisible, scenePhase == .active else { return }
                        switch event {
                        case .chatCatalogChanged, .roleChatMessage, .chatNew, .rolesChanged:
                            scheduleCatalogRefresh()
                        case .roleChatV1Event(_, _, let update)
                            where update.type == .messageStart || update.type == .messageError:
                            scheduleCatalogRefresh()
                        case .chatSectionsChanged:
                            scheduleCatalogRefresh(includeSections: true)
                        case .unknown(let type, _) where type == "chat:room_closed":
                            scheduleCatalogRefresh()
                        default:
                            break
                        }
                    }
                }, remove: realtime.removeObserver)
            }
            .onDisappear { realtimeObserver.clear(remove: realtime.removeObserver) }
            .onChange(of: realtime.connectionRevision) {
                guard isListVisible, realtimeObserver.isActive else { return }
                scheduleCatalogRefresh(includeSections: true)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { scheduleCatalogRefresh(includeSections: true) }
            }
            .onChange(of: showsClosed) { Task { await load() } }
            .alert("Не удалось загрузить чаты", isPresented: errorPresented) {
                Button("Повторить") { Task { await load() } }
                Button("Закрыть", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
            .tfPromptSheet(isPresented: purgePresented, title: "Удалить чат навсегда?",
                           message: "Переписка и вложения пропадут насовсем — вернуть их будет нельзя.",
                           showsCloseButton: false) {
                [TFPromptSheetRow("Удалить навсегда", icon: "trash-2", isDestructive: true) {
                    guard let chat = pendingPurge else { return }
                    pendingPurge = nil
                    Task { await purge(chat) }
                }]
            }
    }

    /// Список ленивый намеренно: строк может быть две сотни (боевая база —
    /// 216 чатов), и `VStack` верстал их все в первом же кадре. Переход
    /// «чаты → чаты роли» ждал эту вёрстку вместе с появлением поля поиска
    /// в шапке (владелец 11.11.2026: «при переходе из чатов в чаты роли идёт
    /// задержка с появлением списка и поля ввода»). `LazyVStack` строит только
    /// то, что видно, — остальное достраивается по прокрутке.
    private var chatScroll: some View {
        ScrollView {
            // Ряд — в обычном стеке над ленивым списком: внутри
            // ленивого их высота пересчитывалась, когда ряд уходил за экран, и
            // лента откатывалась на 76 точек (журнал 12.11.2026).
            VStack(spacing: 0) {
            if openedScope == nil {
                if storiesActive {
                    ChatStoriesRow(stories: stories, motion: storiesMotion,
                                   // Системная кнопка «Чаты» висит в шапке над рядом:
                                   // без отступа кружки уезжают под неё (владелец 06.12.2026).
                                   leadingInset: (isOwner && !isHome) ? 76 : 0)
                }
            }
            // Пилюля разделов и поиска прилипает под шапкой списка.
            // (владелец 12.11.2026: «липкий подзаголовок»).
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
              Section {
               // Зазор до первой сессии от полоски проектов (владелец 13.11.2026).
               Group {
                if showsPureThreads, !isSearchMode,
                   !isHome || selectedChatSection.isEmpty {
                    pureThreadRows
                }
                if isSearchMode {
                    searchResults
                } else if isHome {
                    chatsHome
                } else if rolePersonalChatID != nil {
                    rolePage
                } else if selectedScope == .groups {
                    groupsCatalog
                } else if isLoading && chats.isEmpty {
                    TFLoading(.block)
                } else if visibleRows.isEmpty && selectedRoleDMs.isEmpty {
                    Text("Пока нет сессий.")
                        .tfText(.action)
                        .foregroundStyle(Color.tfDim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.xl)
                } else {
                    sessionList(visibleRows)
                    colleaguesSection
                }
                // Добор высоты короткого списка — последней строкой самого
                // списка: ни рамка, ни вставка снаружи, ни `contentMargins`
                // длину прокрутки не меняли (последний сужал видимую область,
                // проверено журналом).
                if storiesActive, storiesFiller > 0 {
                    Color.clear.frame(height: storiesFiller)
                }
               }
               .padding(.top, ChatStoriesLayout.listTopGap)
              } header: {
                if openedScope == nil {
                    let canManageSections = isOwner && isHome
                    ChatSectionsBar(sections: canManageSections ? sectionVisibility.visibleTabs(chatSections) : [],
                                    selected: $selectedChatSection, query: $query,
                                    edit: canManageSections ? { editSection($0) } : nil,
                                    hide: canManageSections ? { setSectionHidden($0, hidden: true) } : nil,
                                    create: canManageSections ? { editSection(nil) } : nil)
                        .modifier(ChatStoriesSearchFollow(motion: storiesActive ? storiesMotion : nil))
                }
              }
            }
            .padding(.bottom, TFSpacing.xl)
            .contentShape(Rectangle())
            }
        }
        .scrollIndicators(.hidden)
        .scrollPosition($storiesScroll)
        .scrollTargetBehavior(ChatStoriesSnap(rowHeight: storiesActive ? ChatStoriesLayout.rowHeight : 0,
                                              limit: storiesActive && storiesFiller > 0
                                                  ? ChatStoriesLayout.rowHeight : nil,
                                              motion: storiesMotion, wasExpanded: storiesExpanded))
        .onScrollPhaseChange { _, phase, context in
            let wasTracking = storiesMotion.isTracking
            let geometry = context.geometry
            let offset = geometry.contentOffset.y + geometry.contentInsets.top
            storiesMotion.isTracking = phase == .tracking || phase == .interacting
            if storiesMotion.isTracking { storiesMotion.initialPlacement.yieldToUser() }
            if wasTracking && !storiesMotion.isTracking { storiesMotion.dragRelease = offset }
            switch phase {
            case .tracking:
                storiesMotion.dragStart = storiesActive ? offset : nil
                storiesMotion.dragRelease = nil
            case .interacting:
                if storiesActive {
                    storiesMotion.remembersCurrentDrag = true
                    if storiesMotion.dragStart == nil { storiesMotion.dragStart = offset }
                }
            case .idle:
                let changedByUser = storiesMotion.remembersCurrentDrag
                storiesMotion.remembersCurrentDrag = false
                storiesMotion.dragStart = nil
                storiesMotion.dragRelease = nil
                if storiesActive, changedByUser,
                   let mode = ChatStoriesMode.settled(offset: offset, rowHeight: ChatStoriesLayout.rowHeight) {
                    let expanded = mode == .expanded
                    if storiesExpanded != expanded { storiesExpanded = expanded }
                }
            default:
                break
            }
        }
        .onScrollGeometryChange(for: ChatStoriesGeometry.self) { geo in
            ChatStoriesGeometry(offset: geo.contentOffset.y + geo.contentInsets.top,
                                topInset: geo.contentInsets.top,
                                container: geo.containerSize.height,
                                content: geo.contentSize.height,
                                spare: geo.contentSize.height + geo.contentInsets.top
                                    + geo.contentInsets.bottom - geo.containerSize.height)
        } action: { _, geo in
            trackStories(geo)
        }

        .overlay {
            if storiesActive {
                ChatStoriesFlight(stories: stories, motion: storiesMotion)
            }
        }
        .tfScreenBackground()
    }

    private func revealStories() {
        storiesMotion.initialPlacement.yieldToUser()
        if !storiesExpanded { storiesExpanded = true }
        withAnimation(reduceMotion ? nil : TFMotion.standard) { storiesScroll.scrollTo(y: 0) }
    }

    /// Ряд ролей есть только в корне раздела, на «Все чаты».
    private var storiesActive: Bool {
        openedScope == nil && isOwner && isHome && !stories.isEmpty
    }

    /// Владелец 15.11.2026: работающие роли — первыми, затем прежний порядок.
    /// Среди неработающих — Помощник первым, как обычная роль, а затем
    /// свои роли и внешние агенты (прежний порядок до 12.11.2026).
    /// Это автоматический режим; явно сохранённый порядок действует
    /// для ряда и свёрнутой стопки независимо от статуса (12.12.2026).
    private var stories: [ChatStory] {
        let roles = rooms?.roles ?? []
        let secretary = roles.filter { $0.id == Self.assistantID }
        let others = roles.filter { $0.id != Self.assistantID }
        let internalRoles = others.filter { !RoleAvatarAsset.isExternalChatRole(roleKey: $0.roleKey, userID: $0.id) }
        let externalRoles = others.filter { RoleAvatarAsset.isExternalChatRole(roleKey: $0.roleKey, userID: $0.id) }
        let arranged = (secretary + internalRoles + externalRoles)
        let working = Set(arranged.filter { $0.working || $0.personalTurn?.running == true }.map(\.id))
        let ordered = ChatStoriesOrder.resolved(arranged.map(\.id), working: working, stored: storyOrder)
            .compactMap { id in arranged.first { $0.id == id } }
        return ordered.map {
            ChatStory(id: $0.id, name: $0.name, member: $0.member,
                      working: $0.working || $0.personalTurn?.running == true,
                      communicationLinks: $0.communicationLinks ?? [])
        }
    }

    /// Кадр прокрутки → полёт кружков. Новая лента получает сохранённый
    /// режим один раз, когда её геометрия уже допускает нужное положение.
    private func trackStories(_ geo: ChatStoriesGeometry) {
        storiesMotion.update(offset: geo.offset, topInset: geo.topInset)
        if storiesActive {
            // Считается от высоты экрана, а не от нижней вставки: отступ сам
            // входит во вставку, и расчёт от неё замыкался (324 → 0 → 324).
            // Нижняя панель вкладок в расчёт не входит — лишние точки внизу
            // безвредны. +2: запас на дробные точки.
            // Высота прокрутки сама уменьшается на нижний отступ (707 → 256 в
            // журнале), поэтому берём наибольшую виденную — она от отступа не
            // зависит, и расчёт не качается.
            storiesMotion.fullHeight = max(storiesMotion.fullHeight, geo.container)
            let base = geo.content - storiesFiller
            // Наибольшее смещение = высота содержимого минус высота прокрутки,
            // шапка в него не входит (журнал: при 737 содержимого лента
            // упиралась в 30 вместо 106).
            let need = max(0, storiesMotion.fullHeight + ChatStoriesLayout.rowHeight + 2 - base)
            if abs(need - storiesFiller) > 1 {
                storiesFiller = need
            }
        }
        // Не ставим команду в очередь: первый палец или нажатие на стопку
        // имеют приоритет, а геометрия может подтвердить ход только один раз
        // (владелец 07.12.2026: первый жест после установки не двигал ленту).
        guard storiesActive, !storiesMotion.isTracking,
              let target = storiesMotion.initialPlacement.takeTarget(offset: geo.offset, spare: geo.spare,
                                                                     rowHeight: ChatStoriesLayout.rowHeight,
                                                                     mode: storiesExpanded ? .expanded : .compact)
        else { return }
        storiesScroll.scrollTo(y: target)
    }

    /// Сессии деревом: ветки линиями под своей сессией.
    @ViewBuilder
    private func sessionList(_ rows: [(row: RoleSessionRow, chat: RoleChat)]) -> some View {
        ForEach(Array(rows.enumerated()), id: \.element.row.id) { index, item in
            HStack(spacing: 0) {
                if !item.row.lines.isEmpty { SessionBranchLines(lines: item.row.lines) }
                sessionLink(item.chat, isBranch: !item.row.lines.isEmpty)
            }
            .fixedSize(horizontal: false, vertical: true)
            // Под сессией с ветками линии не прерываем разделителем.
            if index < rows.count - 1 {
                let nextLines = rows[index + 1].row.lines
                if nextLines.isEmpty || nextLines == [.detachedBranch] {
                    rowDivider(afterAvatar: rowMember(item.chat) != nil)
                }
            }
        }
    }

    /// Поле поиска: пока введено что-то, вместо секций — выдача по всем чатам.
    private var isSearchMode: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var renamePresented: Binding<Bool> {
        Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })
    }

    private var pinnedIDs: Set<String> {
        Set(pinnedRaw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    private func togglePin(_ chat: RoleChat) {
        var ids = pinnedIDs
        if ids.contains(chat.id) { ids.remove(chat.id) } else { ids.insert(chat.id) }
        pinnedRaw = ids.sorted().joined(separator: ",")
    }

    private func runSearch() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            hits = []
            isSearching = false
            return
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard !Task.isCancelled else { return }
        isSearching = true
        let results = (try? await api.chatSearch(query: text)) ?? []
        guard !Task.isCancelled, text == query.trimmingCharacters(in: .whitespaces) else { return }
        hits = results
        isSearching = false
    }

    private func applyRename() async {
        guard let chat = renameTarget else { return }
        let title = renameText.trimmingCharacters(in: .whitespaces)
        renameTarget = nil
        do {
            _ = try await api.renameRoleChat(id: chat.id, title: title)
            try await refreshList()
        } catch { errorMessage = error.localizedDescription }
    }

    /// Корень раздела: все комнаты списком, чтобы было видно, что выбираешь
    /// (владелец 08.11.2026: «раздел чата сразу на какой-то роли — странно»).
    private var isHome: Bool { selectedScopeRaw == Self.ChatHomeScopeKey }

    /// Корень вкладки — режим ролей: Помощник и остальные роли строками,
    /// внешние агенты и каталог групповых чатов.
    @ViewBuilder
    private var chatsHome: some View {
        if isOwner, selectedChatSection == ChatCatalogSection.unread {
            unreadSessions
        } else if let section = sectionVisibility.visibleTabs(chatSections).first(where: { $0.id == selectedChatSection }) {
            sectionSessions(section)
        } else {
            rolesHome
        }
    }

    @ViewBuilder
    private var unreadSessions: some View {
        let unread = listChats.filter {
            ChatCatalogSection.unreadIncludes($0.unread, roomKind: $0.roomKind,
                                              taskID: $0.taskID, archived: $0.isArchived)
        }
        if isLoading && chats.isEmpty {
            TFLoading(.block)
        } else if unread.isEmpty {
            Text("Нет непрочитанных чатов")
                .tfText(.body)
                .foregroundStyle(Color.tfSub)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.top, TFSpacing.xl)
        } else {
            ForEach(Array(unread.enumerated()), id: \.element.id) { index, chat in
                sessionLink(chat, isBranch: chat.parentChatID != nil || chat.branchOfChatID != nil,
                            includeChildUnread: false)
                if index < unread.count - 1 { rowDivider(afterAvatar: rowMember(chat) != nil) }
            }
        }
    }

    /// Дом режима ролей — прежняя логика до 12.11.2026 (владелец 14.11.2026:
    /// «вернуть всю прежнюю логику режима ролей, а не только лички других
    /// ролей»): Помощник — обычная роль со своей личной комнатой, ниже личные
    /// комнаты остальных ролей, внешние агенты и каталог групповых чатов.
    /// Данные комнат сервер отдаёт как прежде: `c12907ff` спрятал только этот
    /// экран, ничего не удаляя. Режим новых сессий идёт мимо (`chatsHome`).
    @ViewBuilder
    private var rolesHome: some View {
        let pinned = listChats.filter { pinnedIDs.contains($0.id) && $0.taskID == nil && $0.roomKind != "task" }
        if !pinned.isEmpty {
            homeHeader("Закреплённые")
            ForEach(Array(pinned.enumerated()), id: \.element.id) { index, chat in
                sessionLink(chat, isBranch: false)
                if index < pinned.count - 1 { rowDivider(afterAvatar: rowMember(chat) != nil) }
            }
        }
        // Уточнение владельца 14.11.2026: личные комнаты — только по
        // иконкам. Здесь остаются остальные разговоры, без списка ролей.
        let byID = Dictionary(listChats.filter { !$0.isPermanentRoom && $0.taskID == nil && $0.roomKind != "task" && !pinnedIDs.contains($0.id) }
            .map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordinary = RoleSessionList.rows(candidates.filter { byID[$0.id] != nil }, scope: nil)
            .compactMap { row in byID[row.id].map { (row: row, chat: $0) } }
        if !ordinary.isEmpty {
            sessionList(ordinary)
        }

    }

    /// Строка комнаты в корне: имя, последняя реплика и время — как в списке
    /// чатов, тап открывает сессии этой роли. У внешнего агента кружок —
    /// отдельная кнопка: тап ставит своё фото, строка справа открывает чат.
    /// Подсказка на кружке больше не вешается: `externalAgentAvatar` теперь
    /// про портрет в профиле роли (12.11.2026), чужая подсказка здесь врала бы.
    @ViewBuilder
    private func homeRoleRow(_ role: ChatRoomsSnapshot.RoleRoom, photoOnAvatar: Bool = false) -> some View {
        let mine = listChats.filter { $0.others(excluding: session.currentUser?.id).contains { $0.id == role.id } }
        let unread = mine.reduce(0) { $0 + $1.unread }
        // Считаем те же комнаты, что откроются внутри роли: не все чаты, где
        // роль участник (владелец 11.11.2026: «написано 19 комнат,
        // проваливаюсь — две»).
        let roomCount = RoleSessionList.roomsCount(RoleSessionList.count(candidates, scope: .role(role.id), excluding: excludedChatIDs(for: .role(role.id))))
        let preview = dmPreview(role.lastMessage)
        let line = preview.isEmpty ? roomCount : "\(roomCount) · \(preview)"
        // Переход, а не переключение состояния: нижняя панель прячется сама,
        // а свайп слева направо работает системный — шаг назад, как везде в
        // приложении (владелец 08.11.2026).
        let personal = chats.first { $0.id == role.personalChatID }
        let running = role.working || role.personalTurn?.running == true
        let turn = role.personalTurn?.status == "blocked"
            ? role.personalTurn
            : running ? RoomTurn(running: true, status: "working") : role.personalTurn
        if photoOnAvatar {
            HStack(alignment: .center, spacing: 0) {
                avatarPhotoButton(role)
                NavigationLink(value: AppRoute.chatRole(id: role.id)) {
                    ChatListRow(title: role.name,
                                preview: line,
                                time: ChatListTime.label(role.lastMessage?.createdAt),
                                unread: unread,
                                turn: turn,
                                contextLabel: personal?.contextUsage?.label ?? "Контекст —",
                                sessionModel: personal?.sessionModel,
                                workingDirectory: personal?.workingDirectory ?? personal?.workspaceLabel,
                                showsSessionDetails: true,
                                member: nil,
                                omitsAvatar: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chats.rooms.\(role.id)")
            }
        } else {
            NavigationLink(value: AppRoute.chatRole(id: role.id)) {
                ChatListRow(title: role.name,
                            preview: line,
                            time: ChatListTime.label(role.lastMessage?.createdAt),
                            unread: unread,
                            turn: turn,
                            contextLabel: personal?.contextUsage?.label ?? "Контекст —",
                            sessionModel: personal?.sessionModel,
                            workingDirectory: personal?.workingDirectory ?? personal?.workspaceLabel,
                            showsSessionDetails: true,
                            member: role.member)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chats.rooms.\(role.id)")
        }
    }

    /// Кружок внешнего агента. Не внутри ссылки на чат: иначе тап открывает
    /// переписку и фото с телефона поставить нельзя.
    private func avatarPhotoButton(_ role: ChatRoomsSnapshot.RoleRoom) -> some View {
        Button {
            avatarRoleID = role.id
        } label: {
            RoleMemberAvatar(member: role.member, size: ChatListRow.avatarSize)
                .environment(\.tfAvatarAnimationAllowed, false)
                .id("\(role.id)-\(avatarEpoch)")
                .padding(.leading, TFSpacing.screenHorizontal)
                .padding(.trailing, ChatListRow.avatarGap)
                .padding(.vertical, ChatListRow.verticalPadding)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Поставить фото, \(role.name)")
        .accessibilityIdentifier("chats.avatar.\(role.id)")
    }

    /// Кружок внешнего агента, которому открыт редактор фото.
    private var avatarEdit: Binding<AvatarRoleBox?> {
        Binding(
            get: { avatarRoleID.map { AvatarRoleBox(id: $0) } },
            set: { avatarRoleID = $0?.id }
        )
    }

    /// Папки проектов и комнаты внутри них. Папка одной строкой, комнаты —
    /// теми же строками списка, что и везде.
    @ViewBuilder
    private var groupsCatalog: some View {
        let byID = Dictionary(listChats.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sections = groupSections
        ForEach(Array(sections.enumerated()), id: \.offset) { index, section in
            if let title = section.title {
                folderRow(title: title, isOpen: openProjects.contains(title), count: section.ids.count)
                rowDivider()
            }
            let isOpen = section.title.map { openProjects.contains($0) } ?? true
            if isOpen {
                let rooms = section.ids.compactMap { byID[$0] }
                ForEach(Array(rooms.enumerated()), id: \.element.id) { position, chat in
                    sessionLink(chat, isBranch: false)
                    if position < rooms.count - 1 { rowDivider(afterAvatar: rowMember(chat) != nil) }
                }
            }
            if index < sections.count - 1, sections[index + 1].title != nil, !isOpen { rowDivider() }
        }
    }

    /// Строка папки проекта: название проекта и число комнат в нём.
    private func folderRow(title: String, isOpen: Bool, count: Int) -> some View {
        let row = Button {
            withAnimation(TFMotion.standard) {
                if isOpen { openProjects.remove(title) } else { openProjects.insert(title) }
            }
        } label: {
            TFListRow(
                icon: "folder",
                iconStyle: .plain,
                title: title,
                subtitle: RoleSessionList.roomsCount(count),
                trailing: isOpen
                    ? AnyView(Image(systemName: "chevron.down").tfTypeFont(size: 13).foregroundStyle(Color.tfDim))
                    : nil,
                verticalPadding: TFSpacing.sm,
                chevron: isOpen ? .hidden : .shown
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chats.folder.\(title)")
        .accessibilityValue(isOpen ? "Развёрнута" : "Свёрнута")
        // Подсказка на папке снята вместе со сценарием `chatsProjectFolders`
        // (12.11.2026); каталог вернулся — новая подсказка не выдумана.
        return row
    }

    /// Подпись раздела по центру. Это подзаголовок: кегль и гарнитура —
    /// токен «Подзаголовок» из «Настройки → Шрифт». В чате шкала приложения
    /// выключена, поэтому для этой строки её включают обратно: иначе
    /// `.title` уехал бы в чатовый «Заголовок».
    private func homeHeader(_ title: String) -> some View {
        Text(title)
            .tfText(.title)
            .foregroundStyle(Color.tfSub)
            .environment(\.tfTypeSettingsEnabled, true)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, TFSpacing.xs)
    }

    /// Выдача поиска по всем чатам: название, откуда нашлось и кусок текста.
    @ViewBuilder
    private var searchResults: some View {
        if hits.isEmpty {
            Text(isSearching ? "Ищу…" : "Ничего не нашлось.")
                .tfText(.action)
                .foregroundStyle(Color.tfDim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.top, TFSpacing.xl)
        } else {
            ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in
                NavigationLink(value: AppRoute.roleChat(id: hit.chatID)) {
                    ChatListRow(title: hit.title,
                                preview: hit.subtitle ?? "",
                                time: nil, unread: 0, turn: nil)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chats.hit.\(hit.chatID)")
                if index < hits.count - 1 { rowDivider() }
            }
        }
    }

    private func selectHome() {
        // Экран открыт переходом — «назад» один: системный возврат.
        if openedScope != nil {
            dismiss()
            return
        }
        selectedScopeRaw = Self.ChatHomeScopeKey
    }

    // MARK: - Строка сессии

    /// Разделитель отбит до начала текста: у строки с аватаром — за кружком.
    private func rowDivider(afterAvatar: Bool = false) -> some View {
        let extra: CGFloat = afterAvatar ? ChatListRow.avatarSize.rawValue + ChatListRow.avatarGap : 0
        return TFDivider(inset: TFSpacing.screenHorizontal + extra)
    }

    private func sessionLink(_ chat: RoleChat, isBranch: Bool, includeChildUnread: Bool = true) -> some View {
        NavigationLink(value: AppRoute.roleChat(id: chat.id)) {
            chatRow(chat, isBranch: isBranch, includeChildUnread: includeChildUnread)
                .opacity(chat.closedAt == nil ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .contextMenu {
            // Владелец 08.11.2026: «как в GPT — архивировать чат либо
            // удалить насовсем, и понятно, максимально». Никаких «закрыть
            // сессию»: архив и есть уборка, а вернуть можно из архива.
            // Сам архив — пунктом меню, один на все роли.
            Button { togglePin(chat) } label: {
                Label(pinnedIDs.contains(chat.id) ? "Открепить" : "Закрепить",
                      systemImage: pinnedIDs.contains(chat.id) ? "pin.slash" : "pin")
            }
            .accessibilityIdentifier("chats.row.pin")
            if isOwner, !chatSections.isEmpty {
                Menu {
                    ForEach(chatSections) { section in
                        Button {
                            Task { await toggleChat(chat, in: section) }
                        } label: {
                            Label(section.name, systemImage: section.chatIDs.contains(chat.id) ? "checkmark" : "folder")
                        }
                    }
                } label: { Label("Разделы чата", systemImage: "folder") }
            }
            Button { Task { await exportSession(chat) } } label: {
                Label("Экспорт в Markdown", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("chats.row.export")
            if isOwner && !chat.isPermanentRoom {
                Button {
                    renameText = chat.title ?? ""
                    renameTarget = chat
                } label: {
                    Label("Переименовать", systemImage: "pencil")
                }
                .accessibilityIdentifier("chats.row.rename")
            }
            if isOwner && !chat.isArchived && (!chat.isPermanentRoom || chat.roomKind == "personal") {
                Button { Task { await moveToArchive(chat) } } label: {
                    Label("Архивировать чат", systemImage: "archivebox")
                }
                .accessibilityIdentifier("chats.row.archive")
            }
            if isOwner { purgeButton(chat) }
        }
    }

    private func purgeButton(_ chat: RoleChat) -> some View {
        Button(role: .destructive) { pendingPurge = chat } label: {
            Label("Удалить навсегда", systemImage: "trash")
        }
        .accessibilityIdentifier("chats.row.purge")
    }

    private func openExternalRoom(_ agent: RoleChatMember) async {
        do {
            let room = try await api.personalRoom(roleID: agent.id)
            try await refreshList()
            openRoute?(.roleChat(id: room.id))
        } catch { errorMessage = error.localizedDescription }
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }
    private var purgePresented: Binding<Bool> {
        Binding(get: { pendingPurge != nil }, set: { if !$0 { pendingPurge = nil } })
    }
    private func startNewSession() {
        switch selectedScope {
        case .groups: showingCreate = true
        case .role(Self.assistantID): Task { await startPureThread() }
        case .role(let id): Task { await startChat(withRole: id) }
        }
    }

    private var pureThreadRows: some View {
        ForEach(pureThreads) { thread in
            NavigationLink(value: AppRoute.pureThread(id: thread.threadID, roleID: Self.assistantID)) {
                ChatListRow(title: thread.displayTitle, preview: "", time: nil, unread: 0,
                            turn: nil, member: rooms?.role(Self.assistantID)?.member)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("threads.row.\(thread.threadID)")
        }
    }

    private func loadPureThreads() async {
        guard showsPureThreads else { return }
        do {
            let threads = try await api.pureThreads()
            guard !Task.isCancelled else { return }
            pureThreads = threads
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startPureThread() async {
        guard !isCreatingPureThread, let openRoute else { return }
        isCreatingPureThread = true
        defer { isCreatingPureThread = false }
        do {
            let thread = try await api.createPureThread()
            pureThreads.insert(thread, at: 0)
            openRoute(.pureThread(id: thread.threadID, roleID: Self.assistantID))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Новая сессия с ролью — тот же `POST /api/chats`, что у «Чат с
    /// участниками»; без названия: его даст первое сообщение.
    private func startChat(withRole roleID: String) async {
        do {
            let chat = try await api.createRoleChat(title: nil, memberIDs: [roleID])
            try await refreshList()
            openRoute?(.roleChat(id: chat.id))
        } catch { errorMessage = error.localizedDescription }
    }

    /// Экспорт чата в Markdown: одна сессия одним файлом.
    private func exportSession(_ chat: RoleChat) async {
        do {
            let messages = try await api.roleChatMessages(id: chat.id, projection: .full)
            let transcript = RoleChatTranscript(title: rowTitle(chat, isBranch: false), messages: messages)
            try RoleChatMarkdownExport.share(title: rowTitle(chat, isBranch: false), transcripts: [transcript])
        } catch { errorMessage = error.localizedDescription }
    }

    /// «Архивировать чат»: уходит из списка в «Архив», история остаётся и её
    /// можно вернуть.
    private func moveToArchive(_ chat: RoleChat) async {
        do {
            _ = try await api.archiveRoleChat(id: chat.id)
            await hideLocalChat(id: chat.id)
            try await refreshList()
        } catch { errorMessage = error.localizedDescription }
    }

    /// «Удалить насовсем»: работает и без архива (как в GPT), вернуть нельзя —
    /// поэтому сначала подтверждение.
    private func purge(_ chat: RoleChat) async {
        do {
            try await api.purgeRoleChat(id: chat.id)
            if pinnedIDs.contains(chat.id) { togglePin(chat) }
            chats.removeAll { $0.id == chat.id }
            try await refreshList(forceFull: true)
        } catch { errorMessage = error.localizedDescription }
    }

    private func editSection(_ section: ChatSection?) {
        editingChatSection = section
        showingChatSectionEditor = true
    }

    private var chatSectionEditor: some View {
        ChatSectionEditor(section: editingChatSection,
                          chats: chats.filter { $0.taskID == nil && $0.roomKind != "task" },
                          save: { name, ids in
            let saved = try await api.saveChatSection(id: editingChatSection?.id, name: name, chatIDs: ids)
            chatSections.removeAll { $0.id == saved.id }
            chatSections.append(saved)
            chatSections.sort { $0.position < $1.position }
            if let fresh = try? await api.chatSections() { chatSections = fresh }
            if !sectionVisibility.hiddenTabs.contains(saved.id) { selectedChatSection = saved.id }
        }, remove: editingChatSection == nil ? nil : {
            guard let id = editingChatSection?.id else { return }
            try await api.deleteChatSection(id: id)
            chatSections.removeAll { $0.id == id }
            if let fresh = try? await api.chatSections() { chatSections = fresh }
            if selectedChatSection == id { selectedChatSection = "" }
        })
    }

    @ViewBuilder
    private func sectionSessions(_ section: ChatSection) -> some View {
        let included = listChats.filter { section.chatIDs.contains($0.id) && $0.taskID == nil && $0.roomKind != "task" }
        if included.isEmpty {
            Button("Добавить разговоры") { editSection(section) }
                .tfText(.action)
                .padding(TFSpacing.screenHorizontal)
        } else {
            ForEach(Array(included.enumerated()), id: \.element.id) { index, chat in
                sessionLink(chat, isBranch: false)
                if index < included.count - 1 { rowDivider(afterAvatar: rowMember(chat) != nil) }
            }
        }
    }

    private func toggleChat(_ chat: RoleChat, in section: ChatSection) async {
        guard let current = chatSections.first(where: { $0.id == section.id }) else { return }
        do {
            let saved = try await api.setChatSectionMembership(id: current.id, chatID: chat.id,
                                                               included: !current.chatIDs.contains(chat.id))
            if let index = chatSections.firstIndex(where: { $0.id == saved.id }) { chatSections[index] = saved }
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: - Строка чата с ролями

    private func chatRow(_ chat: RoleChat, isBranch: Bool, includeChildUnread: Bool = true) -> some View {
        let childUnread = includeChildUnread
            ? listChats.filter { $0.parentChatID == chat.id }.reduce(0) { $0 + $1.unread }
            : 0
        return ChatListRow(
            title: rowTitle(chat, isBranch: isBranch),
            preview: previewText(chat),
            time: ChatListTime.label(chat.lastMessage?.createdAt),
            unread: chat.unread + childUnread,
            taskTitle: chat.taskTitle,
            turn: chat.turn,
            // Одна форма у всех сессий (владелец 12.11.2026): контекст есть
            // всегда — без замера «0%», — стадия приходит с сервера.
            contextLabel: chat.contextUsage?.label ?? "Контекст —",
            projectName: chat.projectName == chat.title ? nil : chat.projectName,
            sessionModel: chat.sessionModel,
            workingDirectory: chat.workingDirectory ?? chat.workspaceLabel,
            showsSessionDetails: true,
            member: rowMember(chat)
        )
    }

    /// Слева у строки — собеседник, когда он один. В группе лиц несколько,
    /// один кружок за всех не ставится.
    /// Внутри экрана конкретной роли кружка нет вовсе: роль названа заголовком,
    /// а одинаковый кружок у каждой сессии только шумит (владелец 11.11.2026).
    /// В корне вкладки теперь сессии Помощника — у всех один и тот же кружок,
    /// поэтому его тоже нет (владелец 12.11.2026: «тупо, когда все сессии с
    /// одной аватаркой»).
    private func rowMember(_ chat: RoleChat) -> RoleChatMember? {
        // В корне режима ролей кружок нужен: там строки ролей, внешних агентов
        // и групповых комнат стоят вместе (прежний вид, владелец 14.11.2026).
        guard isHome || RoleSessionList.showsAvatar(in: selectedScope) else { return nil }
        let others = chat.others(excluding: session.currentUser?.id)
        return others.count == 1 ? others.first : nil
    }

    private var isRoleCatalog: Bool {
        guard !isHome, case .role = selectedScope else { return false }
        return true
    }

    private func rowTitle(_ chat: RoleChat, isBranch: Bool) -> String {
        if chat.roomKind == "personal" { return "Личная комната" }
        let ownerID = session.currentUser?.id
        if !isHome, case .role(let roleID) = selectedScope,
           chat.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
            let peers = chat.others(excluding: ownerID)
            if peers.count == 1, peers.first?.id == roleID {
                return chat.kind == "group" ? "Групповой чат" : "Чат"
            }
        }
        let title = chat.displayTitle(excluding: ownerID)
        // В дереве и так видно, что это ветка.
        return isBranch && title.hasPrefix("Ветка: ") ? String(title.dropFirst("Ветка: ".count)) : title
    }

    /// В общем каталоге имя отличает участников; внутри роли оно уже в шапке.
    private func dmPreview(_ message: ChatRoomsSnapshot.RoomMessage?) -> String {
        guard let message else { return "" }
        guard !isRoleCatalog else { return message.text }
        let author = rooms?.role(message.fromUserID)?.name
        return author.map { "\($0): \(message.text)" } ?? message.text
    }

    private func previewText(_ chat: RoleChat) -> String {
        guard let last = chat.lastMessage else { return "" }
        let body = last.displayText
        guard !body.isEmpty else { return "" }
        if last.fromUserID == session.currentUser?.id { return "Вы: \(body)" }
        // В общем списке групп имя помогает ориентироваться; внутри роли оно не дублируется.
        if !isRoleCatalog, chat.kind == "group", let name = last.fromUserName, !name.isEmpty {
            return "\(name): \(body)"
        }
        return body
    }

    // MARK: - Загрузка

    /// Чтение локальной базы — в фоне, всегда.
    ///
    /// База на диске: двести с лишним чатов читаются и разбираются из JSON
    /// заметное время. Ждали её на главном потоке — и переход с экрана чатов
    /// в чаты роли вставал вместе со штатным полем поиска в шапке (владелец
    /// 11.11.2026: «наверху поле ввода поиска… задержка какая-то идёт»).
    /// `Task.detached` — не для порядка, а чтобы разбор шёл не там, где рисуют.
    private func localChats(includeClosed: Bool) async -> [RoleChat]? {
        await Task.detached(priority: .userInitiated) {
            try? LocalStore.shared.chats(includeClosed: includeClosed)
        }.value
    }

    /// Дисковый кэш ответов (`ResponseCache`) — тоже чтение файла; в фоне.
    private func cachedChats(includeClosed: Bool) async -> [RoleChat]? {
        await Task.detached(priority: .userInitiated) {
            APIClient().cachedRoleChats(includeClosed: includeClosed)
        }.value
    }

    private func cachedRooms() async -> ChatRoomsSnapshot? {
        await Task.detached(priority: .userInitiated) {
            APIClient().cachedChatRooms()
        }.value
    }

    private func localETag() async -> String? {
        await Task.detached(priority: .userInitiated) {
            LocalStore.shared.syncState(SyncStateKeys.chatsETag)
        }.value
    }

    /// Запись ответа сервера в локальную базу — тоже в фоне: это чтение всех
    /// id, запись (upsert) и уборка лишнего в одной транзакции.
    private func storeChats(_ data: Data, keeping ids: Set<String>, etag: String?) async {
        await Task.detached(priority: .utility) {
            try? LocalStore.shared.upsertChats(data)
            try? LocalStore.shared.hideChats(notIn: ids)
            LocalStore.shared.setSyncState(SyncStateKeys.chatsETag, etag)
        }.value
    }

    private func hideLocalChat(id: String) async {
        await Task.detached(priority: .utility) {
            try? LocalStore.shared.hideChat(id: id)
        }.value
    }

    private func load() async {
        // Локальная база: список виден сразу, без сети. Это первое, что
        // рисуется, — сеть его только обновит.
        if chats.isEmpty, let local = await localChats(includeClosed: showsClosed), !local.isEmpty {
            chats = local
        }
        // Прошлый список из кэша — виден сразу, сеть его обновит.
        if chats.isEmpty, let cached = await cachedChats(includeClosed: showsClosed) { chats = cached }
        if rooms == nil, isOwner { rooms = await cachedRooms() }
        isLoading = true
        defer { isLoading = false }
        do { try await refreshList(forceFull: true) }
        catch is CancellationError { }
        catch {
            // Нет связи или сервер перезапускается, а список уже на экране из
            // локальной базы — окно ничего не даёт, список обновится при
            // следующем заходе или событии (владелец 06.11.2026). Окно — для
            // пустого экрана и настоящих ошибок сервера.
            if case APIError.transport = error, !chats.isEmpty { return }
            errorMessage = error.localizedDescription
        }
    }

    /// `forceFull` — забрать список телом, без отпечатка. Нужен при открытии
    /// экрана: локальная таблица могла сохранить чаты, которых на сервере
    /// уже нет (закрытая или убранная сессия), и ответ 304 вернул бы их в
    /// список. Полный ответ заодно прячет такой хвост — `hideChats`.
    private func refreshList(forceFull: Bool = false, includeSections: Bool = true) async throws {
        listRequestVersion += 1
        let version = listRequestVersion
        let loadsSections = isOwner && includeSections
        if loadsSections { sectionRequestVersion += 1 }
        let sectionsVersion = sectionRequestVersion
        // С отпечатком: список чатов не менялся — сервер отвечает 304, и
        // список не качается заново. Отпечаток лежит в локальной базе,
        // поэтому перезапуск приложения его не теряет.
        let etag = forceFull ? nil : await localETag()
        async let freshChats = api.roleChatsSync(
            includeClosed: showsClosed,
            etag: etag
        )
        let freshRooms: ChatRoomsSnapshot? = isOwner ? try? await api.chatRooms() : nil
        let freshSections: [ChatSection]? = loadsSections ? try? await api.chatSections() : nil
        if let freshSections, sectionsVersion == sectionRequestVersion, !Task.isCancelled {
            chatSections = freshSections
            let resolved = ChatCatalogSection.selection(selectedChatSection, available: freshSections)
            if resolved != selectedChatSection { selectedChatSection = resolved }
        }
        let result = try await freshChats
        guard version == listRequestVersion, !Task.isCancelled else { return }
        if result.notModified {
            // Список не менялся — берём его из локальной базы.
            if let local = await localChats(includeClosed: showsClosed), !local.isEmpty {
                chats = local
            }
        } else {
            let envelope = try api.decode(APIClient.RoleChatsSyncEnvelope.self, from: result.data)
            chats = envelope.chats
            // В базу — сырое тело ответа сервера. Полный список — это ровно то,
            // что видит владелец: всё прочее в локальной таблице устарело
            // (закрытые сессии, уборка, правки с другого устройства). Без
            // уборки «удалённая» сессия возвращалась из базы после перезапуска.
            await storeChats(result.data, keeping: Set(envelope.chats.map(\.id)), etag: result.etag)
        }
        if let freshRooms { rooms = freshRooms }
    }

    private func scheduleCatalogRefresh(includeSections: Bool = false) {
        guard isListVisible, scenePhase == .active else { return }
        catalogRefreshIncludesSections = catalogRefreshIncludesSections || includeSections
        guard catalogRefreshTask == nil else { return }
        catalogRefreshTask = Task { @MainActor in
            // Несколько сигналов одной записи → одно чтение, без опроса.
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            let includeSections = catalogRefreshIncludesSections
            catalogRefreshIncludesSections = false
            catalogRefreshTask = nil
            guard isListVisible, scenePhase == .active else { return }
            try? await refreshList(includeSections: includeSections)
        }
    }

}

/// Линии дерева слева от ветки: отводы и вертикали до следующих веток.
private struct SessionBranchLines: View {
    let lines: [RoleSessionRow.Line]
    private static let levelWidth: CGFloat = 16

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                SessionBranchLineShape(line: line)
                    .stroke(Color.tfDim.opacity(0.6), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                    .frame(width: Self.levelWidth)
            }
        }
        .padding(.leading, TFSpacing.screenHorizontal)
        .accessibilityHidden(true)
    }
}

private struct SessionBranchLineShape: Shape {
    let line: RoleSessionRow.Line

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let x = rect.minX + 1
        switch line {
        case .blank:
            break
        case .through:
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
        case .branch:
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            path.move(to: CGPoint(x: x, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        case .lastBranch, .detachedBranch:
            let startY = line == .detachedBranch ? max(rect.minY, rect.midY - 8) : rect.minY
            path.move(to: CGPoint(x: x, y: startY))
            path.addLine(to: CGPoint(x: x, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
        return path
    }
}

/// Обёртка для шторки фото: роль в списке — строка, `sheet(item:)` ждёт Identifiable.
private struct AvatarRoleBox: Identifiable {
    let id: String
}

/// Что ряду ролей нужно знать о прокрутке списка.
private struct ChatStoriesGeometry: Equatable {
    /// Прокрутка от верха списка.
    var offset: CGFloat
    /// Строка состояния плюс шапка.
    var topInset: CGFloat
    /// Высота самой прокрутки.
    var container: CGFloat
    /// Высота содержимого ленты вместе с добором.
    var content: CGFloat
    /// На сколько список длиннее экрана.
    var spare: CGFloat
}
