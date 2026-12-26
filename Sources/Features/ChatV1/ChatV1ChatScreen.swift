import NewChatCore
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Чат на ядре v1: сохранённая история и живой поток одним списком.
///
/// Экран тонкий: ленту он **читает из базы** одним наблюдением
/// (`ARCHITECTURE-v1.md` §4.1), а сеть только наполняет её — история через
/// `ChatV1HistoryLoading.loadAndSave`, живой ход через `ChatV1LiveStore`.
/// Своей ленты в памяти, склейки двух представлений и `historyIDs` здесь нет:
/// порядок строк задаёт база (сохранённые по `sequence`, черновики в конце).
/// Снимок окна проецируется в устойчивые объекты строк (§4.5): дельта одной
/// реплики не пересобирает список и не декодирует соседей.
/// Экран передаёт блоки компонентам отрисовки. Живой текст получает через
/// `chats:v1:event`; события `chats:live:*` здесь не применяются.
struct ChatV1ChatScreen: View {
    let chat: RoleChat

    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.scenePhase) private var scenePhase
    /// Пилюля открывает чат работающей роли тем же маршрутом.
    @Environment(\.openRoute) private var openRoute
    /// Нужен для двух правил ввода: чья это личная переписка (чужую нельзя
    /// писать) и кого показывать в подсказке «@» — владельца в списке нет.
    @Environment(SessionStore.self) private var session
    /// Голосовой разговор с Помощником владельца: тот же синглтон, что
    /// передаёт `RootShellView` через окружение.
    @Environment(SecretaryVoiceViewModel.self) private var voiceSession: SecretaryVoiceViewModel?
    @State private var store: ChatV1LiveStore
    @State private var draft = ""
    @State private var replyTarget: ChatOwnerReply.Target?
    /// Режим работы хранится по ключу `ChatV1ComposerPolicy.modeStorageKey`.
    @State private var workMode: RoleChatWorkMode
    /// Запись, волна и расшифровка через общий голосовой контроллер.
    /// Шторка серверного замера контекста из композера.
    @State private var isContextSheetOpen = false
    /// Окна лимитов подписки активного провайдера (5ч/неделя/месяц), проценты израсходованного.
    @State private var rateWindows: [ChatComposerRateWindow] = []
    @State private var rateProvider: String? = nil
    @State private var isPromptLibraryOpen = false
    @State private var chatWorkflows: [ChatWorkflowToggle]?
    @State private var workflowsChatID: String?
    @State private var workflowSaving = false
    @State private var workflowLoading = false
    /// Один проигрыватель на комнату — `VoicePlayer`: его читает
    /// голосовой пузырь сохранённой строки через окружение. Второго плеера
    /// и своей логики воспроизведения экран не заводит.
    @State private var player = VoicePlayer()
    /// Ошибка ветвления от сообщения.
    @State private var branchError: String?
    /// Вложения композера: что догружено, сколько загрузок в пути и что не
    /// догрузилось — своё состояние и своя загрузка (`ChatV1Attachments`,
    /// `ARCHITECTURE-v1.md` §4.2). Экран только читает его и передаёт `id`
    /// отправке.
    @State private var attachments = ChatV1Attachments()
    /// Состояние настроек чата и композиция `ChatSessionPanel`
    /// (`ChatV1ComposerSession`, §4.2).
    @State private var composerSession = ChatV1ComposerSession()
    @State private var isPhotoPickerPresented = false
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var isFileImporterPresented = false
    @State private var isCameraPresented = false
    @FocusState private var composerFocused: Bool
    /// Пилюля над полем: отложенные и работающие роли. Хранит сервер.
    @State private var composerStatus = ChatComposerStatus.empty
    @State private var operationConfirmation: ChatOperationConfirmation?
    @State private var operationConfirmationSaving = false
    @State private var workSettingsError: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// План ролей: ревизия растит перечитывание, событие кладётся в полосу
    /// без повторного запроса.
    @State private var workPlanRevision = 0
    @State private var workPlanEvent: JSONValue?
    @State private var chatGoal: ChatGoal?
    @State private var goalReloadID: UUID?
    @State private var resumingGoalID: String?
    @State private var goalResumeError: (id: String, message: String)?
    @State private var replacementGoalID: String?
    @State private var confirmsGoalReplacement = false
    @State private var goalToDismiss: String?
    @State private var confirmsGoalDismissal = false
    @State private var dismissingGoalID: String?
    /// Видимый маркер конца надёжнее оценки высоты LazyVStack.
    @State private var isNearBottomByGeometry = true
    @State private var endMarkerVisible = false
    @State private var scrollDownTick = 0
    @State private var followScrollTick = 0
    private static let feedEndID = "chat-v1-feed-end"
    @State private var scrollFollower = ChatV1ScrollFollower()
    @State private var turnAnchor = ChatV1TurnAnchor()
    private static let feedContentSpace = "chat-v1-feed-content"
    /// «Стоп» уже ушёл: второй тап не шлёт второй запрос.
    @State private var isStopping = false
    @State private var showsComposerCommands = false
    @State private var keyboardUp = false
    @State private var chatAvailableHeight: CGFloat = 0
    @State private var composerAccessoriesHeight: CGFloat = 0
    @State private var composerInputAccessoriesHeight: CGFloat = 0
    /// Высота полосы над полем (пилюля, раскрытый план) в прошлом кадре.
    /// По её приросту держим конец ленты на месте: панель растёт вверх и
    /// иначе поднимает весь видимый текст (владелец 11.12.2026).
    @State private var lastAccessoriesHeight: CGFloat = 0
    @State private var renamedTitle: String?
    @State private var isBranching = false
    /// Устойчивые строки окна базы. Источник — наблюдение базы; проекция
    /// не пересобирает список на каждый снимок (`ARCHITECTURE-v1.md` §4.5).
    /// Автор сохранённой строки — только для вида ленты: своё сообщение
    /// владельца рисуется прежним видом справа. Источник — те же строки
    /// наблюдения базы (`from_user_id`/`from_user_name`), а не роль v1: в
    /// группе `.user` бывает и у другого человека. Состояние вида, не лента:
    /// порядок и содержимое по-прежнему задаёт база. Живёт на объекте строки
    /// проекции, не отдельным словарём экрана.
    @State private var feedProjection = ChatV1FeedProjection()
    /// Раскрытия карточек по id сообщения живут на экране: сохраняются при
    /// пересоздании вида строки и изменении окна базы.
    @StateObject private var feedExpansion = RoleFeedExpansion()
    @State private var feedTask: Task<Void, Never>?
    @State private var feedReadFailed = false
    @State private var feedSnapshotReceived = false
    /// Сколько строк читает наблюдение базы. Начинается со страницы истории
    /// (`ChatV1FeedWindow.pageSize`) и растёт на прочитанную страницу вверх:
    /// окно меньше страницы выглядело бы потерянной историей.
    @State private var feedWindowLimit = ChatV1FeedWindow.pageSize
    /// `sequence` самой старой сохранённой строки на экране — курсор догрузки
    /// вверх.
    @State private var oldestSequence: Int?
    /// Старше того, что показано, в базе ещё есть строки.
    @State private var hasOlderInStore = true
    /// Сервер сказал, что строки старше окна есть. `nil` — сервер такого
    /// признака не отдаёт и прислал чат целиком (`RoleChatMessagesPage.hasMore`).
    @State private var serverHasOlder: Bool?
    /// Первая страница уже ответила: только после этого `serverHasOlder == nil`
    /// значит «сервер прислал чат целиком», а не «ещё не спрашивали».
    @State private var serverAnswerKnown = false
    @State private var isLoadingOlder = false
    /// Своя беда догрузки вверх: страница не разобралась или сервер говорит
    /// «старше есть», а в базе её не видно. Отдельно от `refreshError`, иначе
    /// мелкий сбой подменял бы крупный «история не прочиталась».
    @State private var olderPageError: String?
    /// Курсор, по которому сервер уже отдал страницу, а строк старше не
    /// показалось: повторять тот же запрос бессмысленно. Это НЕ конец истории
    /// — повод для него даёт только `ChatV1FeedWindow.olderEndsHistory`.
    @State private var stalledOlderCursor: Int?
    @State private var isLoadingHistory = true
    @State private var historyFailed = false
    @State private var isSending = false
    @State private var sendError: String?
    @State private var observer: UUID?
    /// Последнее сообщение, до которого комната отмечена прочитанной на сервере.
    @State private var markedReadMessageID: String?
    /// One cancellable refresh for the active room. On a confirmed connection
    /// the unfinished reply is recovered before the rest of the room.
    @State private var roomRefresh = ChatV1RoomRefresh()
    @State private var historyReloadID = UUID()
    /// Лента не обновилась после отправки: вопрос ушёл, но своей строки в
    /// ней нет. Это не `sendError`: само сообщение доставлено.
    @State private var refreshError: String?
    /// Сообщения, по которым уже идёт перечитывание снимка.
    @State private var recovering: Set<String> = []
    /// Отметки чек-листов ленты: состояние из истории, оптимистичные нажатия
    /// и запросы в пути. Одно место на экран — `ChatV1ChecklistStore`.
    @State private var checklist = ChatV1ChecklistStore()
    /// Начало текущего хода роли и номер этого хода — для секундомера пилюли.
    /// Оба приходят с сервера (`live-activity`): местное мгновение сбрасывало
    /// время при каждом входе в чат и оставляло «работает» после ответа роли
    /// (владелец 30.11.2026).
    @State private var submittedQuestionIDs: Set<String> = []
    @State private var composerQuestionSnapshot: ChatV1ComposerQuestion.Snapshot?
    @State private var composerStatusRequestID: UUID?
    @State private var buzzHistoryCursor: Int?
    @State private var composerQuestionReloadTask: Task<Void, Never>?
    @State private var workStartedAt: Date?
    @State private var workTurnID: String?
    /// Сообщение принято, `message.start` ещё не пришёл: пилюля «Отправлено».
    @State private var awaitingServerStart = false
    @State private var pendingSecretInputs: [PendingSecretInput] = []
    @State private var secretInputsRevision = 0
    @State private var openedSecretInput: PendingSecretInput?
    private let api = APIClient()
    private let feedDatabase: LocalStore
    private let buzzClient: BuzzPrivateChatClient?

    init(chat: RoleChat) {
        self.init(chat: chat, feedDatabase: .shared, buzzClient: nil)
    }

    /// Открывает защищённый чат с отдельной базой только после unlock.
    init(chat: RoleChat, unlockedBuzzClient: BuzzPrivateChatClient, privateFeed: LocalStore) {
        self.init(chat: chat, feedDatabase: privateFeed, buzzClient: unlockedBuzzClient)
    }

    private init(chat: RoleChat, feedDatabase: LocalStore, buzzClient: BuzzPrivateChatClient?) {
        self.chat = chat
        self.feedDatabase = feedDatabase
        self.buzzClient = buzzClient
        _store = State(initialValue: ChatV1LiveStore(conversationID: chat.id, drafts: feedDatabase))
        // Восстанавливаем сохранённый режим этого чата.
        let saved = UserDefaults.standard.string(
            forKey: ChatV1ComposerPolicy.modeStorageKey(createdBy: chat.createdBy, chatID: chat.id))
        _workMode = State(initialValue: ChatV1ComposerPolicy.initialMode(
            savedRawValue: saved,
            hasOwnSettings: chat.hasOwnSettings,
            available: RoleChatWorkMode.available(in: chat)))
    }

    /// Участники-роли: их реплики в истории — ответ роли.
    private var roleMemberIDs: Set<String> {
        Set(chat.members.filter { $0.roleKey != nil }.map(\.id))
    }

    var body: some View {
        ZStack { feed }
            // Владелец 19.11.2026: «убери только в самом уже чате, чтобы не
            // крутились видеоролики» — аватарки маленькие, ролики жгли
            // процессор. В открытом чате портреты ролей статичны.
            .environment(\.tfAvatarAnimationAllowed, false)
            .environment(\.chatV1FeedExpansion, feedExpansion)
            // Одноразовый секретный ввод: адрес маршрута знает только экран,
            // виджет секрета получает отправку отсюда (10.12.2026).
            .environment(\.tfSecretInputEndpoint, secretInputEndpoint)
            // Форма и кнопки в ленте отправляют ответ обычной репликой
            // (11.12.2026): прав у блока нет шире, чем у сообщения владельца.
            .environment(\.tfFormEndpoint, formEndpoint)
            // Серверное действие интеграции: поля и кнопки грузит сервер по
            // action_id, нажатие исполняет он же (11.12.2026).
            .environment(\.tfActionFormEndpoint, actionFormEndpoint)
            .keyboardDismissShield(isActive: composerFocused || keyboardUp) {
                dismissComposerKeyboard()
            }
            // Прозрачная панель даёт ленте пройти позади пилюли и поля. Safe
            // area оставляет место для конца ленты; её реальный маркер ниже
            // остаётся целью прокрутки, без расчёта высоты панели вручную.
            .chatComposerBar { composerChrome }
            .task(id: canUseSecretInput && scenePhase == .active ? chat.id : nil) {
                guard canUseSecretInput else {
                    pendingSecretInputs = []
                    openedSecretInput = nil
                    return
                }
                guard scenePhase == .active else { return }
                await refreshPendingSecretInput()
            }
            .task(id: pendingSecretInputs.first?.id) {
                // Истечение срока — один локальный переход, а не новый GET.
                guard let request = pendingSecretInputs.first, let expiry = request.expiryDate else { return }
                do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
                catch { return }
                guard !Task.isCancelled, pendingSecretInputs.first?.id == request.id else { return }
                pendingSecretInputs.removeFirst() // следующий запрос получит собственный task id
            }
            .hideComposerScrollEdgeEffect()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chatAvailableHeight = $0 }
            // Секундомер строки действий: ход начался — спрашиваем сервер, когда он
            // начался на самом деле; кончился — счётчик снимаем сразу.
            .onChange(of: feedProjection.isWorking) { _, working in
                if working { awaitingServerStart = false }
                if working {
                    Task { await syncWorkStart() }
                } else {
                    clearWorkStart()
                    if scenePhase == .active {
                        Task {
                            await loadRateWindows(force: true)
                            if buzzClient == nil, chat.hasOwnSettings { await composerSession.controls.load(chat: chat) }
                        }
                    }
                }
            }
        .tfScreenBackground()
        // Голосовой пузырь сохранённой строки берёт
        // плеер из окружения — один на всю комнату.
        .environment(player)
        // Голосовой разговор — справа в шапке рядом с меню (владелец 03.12.2026).
        .navigationTitle(renamedTitle ?? (showsNewThreadStarter ? "Новый тред" : chat.title ?? "Чат"))
        .navigationBarTitleDisplayMode(.inline)
        // Меню треда и отдельный голосовой разговор в шапке.
        .chatV1ThreadMenu(chat: chat, isReadOnly: isReadOnlyDirectRoom,
            composerSession: composerSession, workMode: $workMode,
            onOpenChat: { openRoute?(.roleChat(id: $0.id)) },
            onRenamed: { renamedTitle = $0 }, onShowCommands: { showsComposerCommands = true },
            onShowPrompts: { isPromptLibraryOpen = true },
            onCall: canStartVoiceCall ? { Task { await voiceSession?.start(chatID: chat.id) } } : nil)
        // Отдельный круг контекста открывает замер и действия сессии.
        // «База знаний»: заготовки промптов и навыки роли (владелец 04.12.2026).
        .tfSheet(isPresented: $isPromptLibraryOpen) {
            ChatPromptLibrarySheet(
                chatID: chat.id,
                skillRoles: promptLibraryRoles,
                onInsert: { draft = [draft, $0].filter { !$0.isEmpty }.joined(separator: "\n\n") },
                onSelectSkill: { command, role in
                    draft = command.insertingSkill(into: draft, addressedTo: promptLibraryNeedsAddress ? role.key : nil)
                }
            )
        }

        .tfSheet(isPresented: $isContextSheetOpen) {
            ChatV1ContextSheet(chat: chat, controls: composerSession.controls,
                rateWindows: rateWindows,
                quotaProvider: rateProvider,
                modelChoice: chat.hasOwnSettings ? composerSession.modelChoice : nil,
                refreshHistory: { _ = await reloadHistory() })
        }
        // Ветка от сообщения: существующий серверный POST /chats/:id/branch в
        // режиме inherited: сервер переносит контекст до точки ветвления.
        .environment(\.chatForkAction, forkAction)
        .overlay(alignment: .top) {
            TFErrorBanner(branchError, variant: .inline)
                .padding(.horizontal, TFSpacing.screenHorizontal)
        }
        .onAppear { ChatSectionState.shared.hold("chat-v1." + chat.id) }
        .task {
            if buzzClient == nil { subscribe() }
            watchFeed()
            if let buzzClient {
                await observeBuzzChanges(buzzClient)
                return
            }
            await refreshConnectedRoom(reconnect: false)
        }
        // Лимиты Go (владелец 06.12.2026) обновляются при входе и завершении
        // хода, а не по минутному таймеру открытого чата (13.12.2026).
        .task(id: chat.id) { await reloadChatGoal() }
        .task(id: chat.id) { await reloadComposerStatus() }
        .task(id: chat.id) { await loadOperationConfirmation() }
        .task(id: chat.id) { await loadChatWorkflows() }
        .onChange(of: composerSession.modelChoice.selected) { _, _ in
            Task { await loadRateWindows(force: true) }
        }
        // Настройки читаются с сервера при изменении участников.
        .task(id: chat.members.map(\.id)) {
            if buzzClient == nil { await composerSession.load(chat: chat) }
        }
        // Комната открыта — всё в ней прочитано (владелец 20.11.2026: красные
        // кружки чатов копились). Новая последняя строка обновляет отметку.
        .task(id: feedProjection.rows.last?.messageID) {
            await markRoomRead()
            if buzzClient == nil, chat.hasOwnSettings { await composerSession.controls.load(chat: chat) }
        }
        .onDisappear {
            ChatSectionState.shared.release("chat-v1." + chat.id)
            #if DEBUG
            NSLog("[ChatV1Feed] disappear chat=%@", chat.id)
            #endif
            if let observer { realtime.removeObserver(observer) }
            observer = nil
            roomRefresh.cancel()
            composerQuestionReloadTask?.cancel()
            composerQuestionReloadTask = nil
            feedTask?.cancel()
            feedTask = nil
            // Уход из чата не должен оставлять недописанный черновик в окне
            // записи: хвост ответа пишется сразу.
            store.flushDrafts()
            // При уходе из комнаты останавливаем воспроизведение.
            player.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .tfSheet(isPresented: $showsComposerCommands) {
            ChatCommandPicker(
                commands: composerSession.controls.commands,
                errorText: composerSession.controls.errorText,
                onRefresh: { Task { await composerSession.controls.load(chat: chat) } }
            ) { command in
                draft = command.inserting(into: draft)
                composerFocused = true
            }
        }
    }

    // MARK: - Лента

    /// Плашка сбоя снимка — только для сообщения, у которого есть строка в
    /// ленте: иначе она всплывала бы над пустым экраном.
    private var unrecoveredMessageIDs: Set<String> {
        let shown = Set(feedProjection.rows.map(\.messageID))
        return store.snapshotFailures.intersection(shown)
    }

    /// Приветствие — только у нового обычного треда Помощника, не у
    /// остальных ролей, групп, веток или ещё не прочитанной истории.
    private var showsNewThreadStarter: Bool {
        chat.isAssistantOnly && chat.hasOwnSettings && chat.roomKind == nil &&
        chat.parentChatID == nil && chat.branchOfChatID == nil &&
        chat.effectiveCallRoleID == nil && chat.lastMessage == nil &&
        !chat.isArchived && chat.closedAt == nil &&
        session.currentUser?.role == .owner && !isReadOnlyDirectRoom &&
        buzzClient == nil && serverAnswerKnown && feedSnapshotReceived &&
        !historyFailed && !feedReadFailed && !isLoadingHistory &&
        serverHasOlder != true && feedProjection.rows.isEmpty &&
        !isSending && !awaitingServerStart && !feedProjection.isWorking
    }

    @ViewBuilder
    private var feed: some View {
        if isLoadingHistory, feedProjection.rows.isEmpty {
            TFLoading(.block)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if historyFailed || feedReadFailed, feedProjection.rows.isEmpty {
            TFEmptyState(
                icon: "bubble.left",
                text: "История не загрузилась",
                description: "Проверьте связь и попробуйте ещё раз.",
                actionTitle: "Повторить",
                action: { watchFeed(); Task { await reloadHistory() } }
            )
        } else {
            ScrollViewReader(content: scrollableFeed)
                .overlay {
                    if showsNewThreadStarter && !keyboardUp && !composerFocused {
                        ChatV1NewThreadStarter(workspace: composerSession.workspaceChoice)
                    }
                }
        }
    }

    private func scrollableFeed(_ reader: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.lg) {
                ForEach(feedProjection.rows) { row in
                    ChatV1ProjectedMessageRow(
                        row: row,
                        checklist: checklistContext(messageID: row.messageID),
                        currentUserID: session.currentUser?.id,
                        // Кнопки HTML-панелей роли требуют того же
                        // права, что и прежний экран: владелец и не
                        // личка ролей только для чтения.
                        allowsCommands: session.currentUser?.role
                            .allowsPanelCommands(isReadOnlyRoom: isReadOnlyDirectRoom) ?? false,
                        feed: feedProjection,
                        isReadOnly: isReadOnlyDirectRoom,
                        isSending: isSending,
                        onReply: { replyTarget = $0; composerFocused = true },
                        onRetry: { pending in
                            guard !isSending else { return }
                            isSending = true
                            Task { await deliver(pending) }
                        },
                        hidesQuestionText: openedSecretInput == nil && composerQuestion?.messageID == row.messageID,
                        workStartedAt: workStartedAt,
                        // Запрос остановки обращения выполняет экран.
                        onStopCoordination: { messageID in
                            try await api.stopRoleCoordination(
                                chatID: chat.id, messageID: messageID)
                        },
                        isCoordinationExpanded: feedExpansion.isExpanded(
                            RoleFeedExpansionKey.coordination(message: row.messageID)
                        ),
                        onToggleCoordination: {
                            feedExpansion.toggle(
                                RoleFeedExpansionKey.coordination(message: row.messageID))
                        },
                        // Подробности шага загружаются по серверному id.
                        stepDetailLoader: { stepID in
                            try? await api.messageStep(
                                chatID: chat.id, messageID: row.messageID, stepID: stepID)
                        },
                        // Вставка изменённых файлов — в ту же строку ввода.
                        onInsertCodeChanges: { text in
                            draft = draft.isEmpty ? text : draft + "\n\n" + text
                            composerFocused = true
                        },
                        // Раскрытие трудностей хода — тот же механизм ленты.
                        isTurnReviewExpanded: feedExpansion.isExpanded(
                            RoleFeedExpansionKey.turnReview(message: row.messageID)
                        ),
                        onToggleTurnReview: {
                            feedExpansion.toggle(
                                RoleFeedExpansionKey.turnReview(message: row.messageID))
                        },
                        // «Записать как навык» — сервер сам решает,
                        // записан ли навык (409 = уже записан); после
                        // ответа — та же перечитка истории.
                        onSaveSkill: { messageID in
                            try await api.saveRoleChatSkill(chatID: chat.id, messageID: messageID)
                            _ = await reloadHistory()
                        }
                    )
                    .background {
                        if turnAnchor.rowID == row.messageID {
                            let needsPosition = turnAnchor.positionRequest == row.messageID
                            Color.clear.onGeometryChange(for: ChatV1TurnAnchor.Measurement.self) { geometry in
                                .init(id: row.messageID,
                                      y: geometry.frame(in: .named(Self.feedContentSpace)).minY.rounded(),
                                      viewportY: needsPosition
                                          ? geometry.frame(in: .scrollView(axis: .vertical)).minY.rounded() : nil)
                            } action: { measurement in
                                turnAnchor.updateRowTop(measurement)
                            }
                        }
                    }
                }
                if feedReadFailed {
                    TFButton("Лента не обновляется. Повторить", icon: "arrow.clockwise", variant: .outline) {
                        watchFeed()
                    }
                }
                if !unrecoveredMessageIDs.isEmpty {
                    snapshotFailureFooter
                }
                VStack(spacing: 0) {
                    feedEndMarker
                        .background {
                            if let id = turnAnchor.rowID {
                                Color.clear.onGeometryChange(for: ChatV1TurnAnchor.Measurement.self) { geometry in
                                    .init(id: id, y: geometry.frame(in: .named(Self.feedContentSpace)).maxY.rounded())
                                } action: { measurement in
                                    if turnAnchor.updateTailBottom(measurement), scrollFollower.canFollow {
                                        followScrollTick += 1
                                    }
                                }
                            }
                        }
                    Color.clear.frame(height: turnAnchor.spacerHeight)
                        .accessibilityHidden(true)
                }
                // Direct LazyVStack child: the inner marker is not materialized
                // when reading far above the end, and scrollTo silently failed.
                .id(Self.feedEndID)
            }
            .coordinateSpace(name: Self.feedContentSpace)
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.lg)
        }
        .environment(\.chatV1ActionDetailLoader, { messageID, stepID in
            try? await api.messageStep(chatID: chat.id, messageID: messageID, stepID: stepID)
        })
        .hideComposerScrollEdgeEffect()
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(scrollFollower.canFollow && !turnAnchor.blocksTailFollow ? .bottom : nil, for: .sizeChanges)
        .onScrollGeometryChange(for: ChatV1ScrollFollower.Sample.self) { geometry in
            Self.followSample(geometry)
        } action: { _, sample in
            if isNearBottomByGeometry != sample.isNearEnd { isNearBottomByGeometry = sample.isNearEnd }
            // containerSize already represents the safe scroll viewport. The
            // system bar/keyboard insets must not be subtracted a second time.
            let viewportHeight = max(0, sample.viewportHeight)
            if turnAnchor.viewport != viewportHeight { turnAnchor.updateViewport(viewportHeight) }
            if scrollFollower.observe(sample), !turnAnchor.blocksTailFollow { followScrollTick += 1 }
        }
        .onScrollPhaseChange { _, phase, context in
            switch phase {
            case .tracking:
                // A tap on an action or a nested scrolling list is not a drag of the feed.
                break
            case .interacting, .decelerating:
                turnAnchor.detachForUserScroll()
                scrollFollower.userScrollBegan()
            case .idle:
                scrollFollower.userScrollEnded(at: Self.followSample(context.geometry),
                                               endMarkerVisible: endMarkerVisible)
            case .animating:
                break
            @unknown default:
                break
            }
        }
        // Верх ленты — граница окна: подгружаем страницу старше. Решение
        // — `ChatV1FeedWindow`, чтение — база (курсор `sequence`).
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y - geometry.contentInsets.top < 40
        } action: { _, atTop in
            guard atTop else { return }
            Task { await loadOlderPage() }
        }
        .task(id: turnAnchor.positionRequest) {
            guard let id = turnAnchor.positionRequest else { return }
            // The database projection and LazyVStack layout are separate.
            // scrollTo immediately after projection can silently clamp to
            // the old content extent, particularly while the keyboard moves.
            // Wait for layout, verify the visible row, and retry only twice.
            do {
                try await Task.sleep(for: .milliseconds(40))
                for attempt in 0..<3 {
                    guard !Task.isCancelled, turnAnchor.positionRequest == id else { return }
                    scrollFollower.resume()
                    withAnimation(reduceMotion || attempt > 0 ? nil : .smooth(duration: 0.26, extraBounce: 0)) {
                        reader.scrollTo(id, anchor: .top)
                    }
                    try await Task.sleep(for: .milliseconds(attempt == 0 ? 320 : 100))
                    guard !Task.isCancelled, turnAnchor.positionRequest == id else { return }
                    if turnAnchor.didPosition(id) { return }
                }
                // Do not trap the feed behind an impossible anchor. A new
                // message starts its own request; manual scrolling stays free.
                turnAnchor.abandonPosition(id)
            } catch { return }
        }
        .task(id: scrollDownTick) {
            guard scrollDownTick > 0 else { return }
            let request = scrollDownTick
            turnAnchor.clear()
            scrollFollower.resume()
            // Clear the spacer first and wait for the real lazy tail layout.
            // Retry once with no animation if a resize was still in flight.
            do {
                try await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, scrollDownTick == request, scrollFollower.canFollow else { return }
                moveToFeedBookmark(reader)
                try await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled, scrollDownTick == request, scrollFollower.canFollow,
                      !endMarkerVisible else { return }
                withTransaction(Transaction(animation: nil)) { reader.scrollTo(Self.feedEndID, anchor: .bottom) }
            } catch { return }
        }
        .onChange(of: followScrollTick) { _, _ in
            if scrollFollower.canFollow, !turnAnchor.blocksTailFollow { moveToFeedBookmark(reader) }
        }
        // Панель над полем выросла или сжалась (раскрылся план из пилюли,
        // пришёл новый вопрос): конец ленты остаётся тем же местом на экране.
        // Раньше inset пересчитывался системой, а прокрутка за ним не шла —
        // лента дёргалась вверх рывком (владелец 11.12.2026).
        .onChange(of: composerAccessoriesHeight) { _, height in
            keepFeedTailOnPanelChange(reader, height: height)
        }
    }

    // Reserve below the last line, with a marker on its last point. The
    // arrow can disappear on real visibility even if LazyVStack's estimate
    // of the end is temporarily wrong.
    private var feedEndMarker: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: ChatV1ScrollFollower.reserve - 1)
            Color.clear.frame(height: 1)
                .onScrollVisibilityChange(threshold: 0.01) { endMarkerVisible = $0 }
                .onDisappear { endMarkerVisible = false }
        }
        .accessibilityHidden(true)
    }

    private var isNearBottom: Bool {
        !scrollFollower.showsDownButton(estimatedNearEnd: isNearBottomByGeometry,
                                        endMarkerVisible: endMarkerVisible)
    }

    private static func followSample(_ geometry: ScrollGeometry) -> ChatV1ScrollFollower.Sample {
        .init(contentHeight: geometry.contentSize.height.rounded(),
              viewportHeight: geometry.containerSize.height.rounded(),
              offsetY: geometry.contentOffset.y.rounded(),
              topInset: geometry.contentInsets.top.rounded(),
              bottomInset: geometry.contentInsets.bottom.rounded())
    }

    /// Панель над полем выросла или сжалась — конец ленты остаётся тем же
    /// местом на экране. Раньше раскрытие плана из пилюли сдвигало ленту
    /// вверх рывком: safe area пересчитывала inset, а прокрутка за ней нет.
    /// Теперь, если владелец у конца ленты, конец держится внизу без
    /// анимации (сама панель анимируется), а если он читает выше — не
    /// двигаем ничего: позиция сообщений не зависит от высоты панели.
    private func keepFeedTailOnPanelChange(_ reader: ScrollViewProxy, height: CGFloat) {
        let growth = height - lastAccessoriesHeight
        lastAccessoriesHeight = height
        guard abs(growth) >= 1, scrollFollower.canFollow, !turnAnchor.blocksTailFollow else { return }
        // Считаем, был ли конец на экране ДО изменения: inset уже новый, а
        // прокрутка ещё старая, поэтому прирост панели вычитаем из расстояния.
        let wasAtTail = scrollFollower.distanceToEnd - max(0, growth)
            <= ChatV1ScrollFollower.reattachDistance
        guard wasAtTail || endMarkerVisible else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(Self.feedEndID, anchor: .bottom)
        }
    }

    private func moveToFeedBookmark(_ reader: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.24, extraBounce: 0)) {
            reader.scrollTo(Self.feedEndID, anchor: .bottom)
        }
    }

    /// Ответ не восстановился целиком: говорим прямо и даём повторить.
    /// Молчание здесь означало бы вечный недописанный пузырь.
    private var snapshotFailureFooter: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text("Ответ не восстановился: часть текста могла не дойти.")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
                .frame(maxWidth: .infinity, alignment: .leading)
            TFButton("Повторить", icon: "arrow.clockwise", variant: .outline) {
                Task { await recoverSnapshots() }
            }
        }
    }

    // MARK: - Ввод

    /// Нижняя панель: план работы, статус ролей и композер.
    private var composerChrome: some View {
        VStack(spacing: 0) {
            composerAccessories
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerAccessoriesHeight = $0 }
            composer
        }
        .padding(.bottom, composerFocused ? TFSpacing.xs : 0)
    }

    private var canUseSecretInput: Bool {
        buzzClient == nil && session.currentUser?.role == .owner && !isReadOnlyDirectRoom
    }

    @MainActor private func refreshPendingSecretInput() async {
        guard canUseSecretInput, scenePhase == .active else { return }
        secretInputsRevision += 1
        let revision = secretInputsRevision
        guard let requests = try? await api.pendingSecretInputs(chatID: chat.id),
              !Task.isCancelled, canUseSecretInput, scenePhase == .active,
              revision == secretInputsRevision else { return }
        let now = Date()
        pendingSecretInputs = requests.filter { $0.expiryDate.map { $0 > now } ?? true }
    }

    private var composerQuestion: ChatV1ComposerQuestion? {
        ChatV1ComposerQuestion.pending(
            server: composerQuestionSnapshot,
            history: feedProjection.openQuestions,
            excluding: submittedQuestionIDs,
            canAnswer: !isReadOnlyDirectRoom && session.currentUser?.role == .owner
        )
    }

    private var openSecretInputAction: (() -> Void)? {
        guard canUseSecretInput, let request = pendingSecretInputs.first else { return nil }
        return {
            dismissComposerKeyboard()
            openedSecretInput = request
        }
    }

    private var expandedSecretInput: AnyView? {
        guard canUseSecretInput, let request = openedSecretInput else { return nil }
        return AnyView(
            SecretFormWidget(data: WidgetData(raw: [
                "secret_request_id": request.id, "title": request.title, "purpose": request.purpose,
                "fields": request.fields.map { ["id": $0.id, "label": $0.label] }
            ]))
            .id(request.id)
            .environment(\.tfSecretInputEndpoint, secretInputEndpoint)
        )
    }

    private func closeSecretInput() {
        dismissComposerKeyboard()
        openedSecretInput = nil
    }

    private var composerQuestionContent: AnyView? {
        guard let pending = composerQuestion else { return nil }
        return AnyView(
            ChatV1QuestionCardView(
                chatID: chat.id,
                question: pending.question,
                bodyMaxHeight: min(320, max(64, chatAvailableHeight * 0.42))
            ) {
                submittedQuestionIDs.insert(pending.question.id)
                awaitingServerStart = true
                Task {
                    await reloadComposerStatus()
                    await refreshAnsweredQuestion(messageID: pending.messageID)
                }
            }
            .id(pending.question.id)
        )
    }

    private var composerQuickReplies: (messageID: String, replies: [String])? {
        guard let ownerID = session.currentUser?.id, !isReadOnlyDirectRoom,
              !feedProjection.isWorking, !isSending, !awaitingServerStart,
              composerStatus.queued.isEmpty else { return nil }
        return feedProjection.latestQuickReplies(ownerID: ownerID)
    }

    private func quickReplyCarousel(_ replies: [String], messageID: String) -> some View {
        ScrollView(.horizontal) {
            TFGlassGroup(spacing: 0) {
                HStack(spacing: TFSpacing.sm) {
                    ForEach(replies.indices, id: \.self) { index in
                        let reply = replies[index]
                        Button {
                            guard !attachments.isUploading,
                                  let current = composerQuickReplies,
                                  current.messageID == messageID, current.replies.contains(reply) else { return }
                            draft = reply
                            send()
                        } label: {
                            Text(reply)
                                .tfText(.action)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, TFSpacing.md)
                                .frame(height: ChatComposerPill.segmentHeight)
                                .voiceCapsuleSurface()
                                .frame(minWidth: TFHitTarget.min, minHeight: TFHitTarget.min)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(attachments.isUploading)
                        .accessibilityIdentifier("chat.quickReply.\(index)")
                    }
                }
            }
        }
        .contentMargins(.horizontal, TFSpacing.lg, for: .scrollContent)
        .frame(height: TFHitTarget.min)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("chat.quickReplies")
    }

    private var composerAccessories: some View {
        let quickReplies = composerQuickReplies
        let composerWorking = composerStatus.buzzWork?.running ?? feedProjection.isWorking
        let canStop = composerStatus.canStopTurn(streaming: feedProjection.isWorking)
        return VStack(spacing: 0) {
            ChatWorkPlanStrip(
                chatID: chat.id,
                members: chat.members,
                revision: workPlanRevision,
                event: workPlanEvent
            ) { plans, deletePlan in
                ChatComposerPill(
                    plans: ownRolePlans(plans),
                    members: chat.members,
                    status: composerStatus,
                    onDeletePlan: !isReadOnlyDirectRoom && session.currentUser?.role == .owner ? deletePlan : nil,
                    onOpenChat: { openRoute?(.roleChat(id: $0)) },
                    onSendNow: { item in
                        Task { await reloadComposerStatus { try await api.sendQueuedNow(chatID: chat.id, messageID: item.messageID) } }
                    },
                    onRemove: { item in
                        Task { await reloadComposerStatus { try await api.removeQueued(chatID: chat.id, messageID: item.messageID) } }
                    },
                    onStop: canStop ? { Task { await stopTurn() } } : nil,
                    showsScrollDown: !isNearBottom,
                    onScrollDown: { scrollDownTick += 1 },
                    showsSent: ChatV1ComposerPolicy.turnChrome(
                        isWorking: composerWorking,
                        queued: !composerStatus.queued.isEmpty,
                        awaitingServerStart: awaitingServerStart) == .sent,
                    isWorking: composerWorking,
                    // Владелец 04.12.2026: зазор до поля уменьшен вдвое.
                    bottomGap: (TFSpacing.xs - 1) / 2,
                    showsPlanTrailingDivider: false,
                    goal: chatGoal,
                    onPrepareGoalReplacement: isReadOnlyDirectRoom ? nil : prepareGoalReplacement,
                    showsWorkingSegment: false,
                    onResumeGoal: !isReadOnlyDirectRoom && session.currentUser?.role == .owner ? resumeGoal : nil,
                    isResumingGoal: resumingGoalID != nil,
                    goalResumeError: goalResumeError?.id == chatGoal?.id ? goalResumeError?.message : nil,
                    onDismissGoal: !isReadOnlyDirectRoom && session.currentUser?.role == .owner ? requestGoalDismissal : nil,
                    isDismissingGoal: dismissingGoalID != nil,
                    onOpenSecretInput: openSecretInputAction,
                    secretInputContent: expandedSecretInput,
                    secretInputMaxHeight: min(250, max(100, chatAvailableHeight * 0.38)),
                    onCloseSecretInput: closeSecretInput,
                    questionContent: composerQuestionContent
                )
                // Пилюля стояла слишком высоко у поля ввода: небольшой отступ
                // сверху (владелец 19.11.2026).
                .padding(.top, TFSpacing.xs)
                .hintAnchor(HintAnchorID.chatLiveActivity)
            }
            if !isReadOnlyDirectRoom, !typedMentionCandidates.isEmpty {
                mentionSuggestions
            }
            let slashCommands = ChatSlashCommand.suggestions(for: draft, from: composerSession.controls.commands)
            if !slashCommands.isEmpty {
                ChatSlashSuggestions(commands: slashCommands) { command in
                    draft = command.inserting(into: draft)
                    composerFocused = true
                }
            }
            if let reply = replyTarget, !isReadOnlyDirectRoom {
                HStack(alignment: .top, spacing: TFSpacing.sm) {
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        Text("В ответ на").tfText(.meta).foregroundStyle(Color.tfSub)
                        Text(reply.excerpt).tfText(.action).foregroundStyle(Color.tfText).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Button { replyTarget = nil } label: {
                        Image(systemName: "xmark").frame(width: TFHitTarget.min, height: TFHitTarget.min)
                    }
                    .accessibilityLabel("Не отвечать")
                }
                .padding(.horizontal, TFSpacing.lg)
                .accessibilityIdentifier("chat.replyDraft")
            }
            if let quickReplies {
                quickReplyCarousel(quickReplies.replies, messageID: quickReplies.messageID)
                    .id(quickReplies.messageID)
                    .transition(.opacity)
            }
        }
        .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion),
                   value: quickReplies?.messageID)
        .animation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion),
                   value: composerQuestion?.question.id)
    }

    private var composerAvailableHeight: CGFloat {
        max(0, chatAvailableHeight - composerAccessoriesHeight - composerInputAccessoriesHeight
            - TFSpacing.sm - TFSpacing.xs
            - (composerInputAccessoriesHeight > 0 ? TFSpacing.sm : 0)
            - (composerFocused ? TFSpacing.xs : 0))
    }

    /// Живой звонок — только владельцу и только в личной переписке с
    /// Помощником владельца: то же условие, что было у кнопки в шапке
    private var canStartVoiceCall: Bool {
        session.currentUser?.role == .owner
            && chat.members.count == 2
            && chat.members.contains { $0.id == "u-secretary" }
            && voiceSession != nil
    }

    private var composer: some View {
        VStack(spacing: 0) {
            // Сообщения над полем держат свой боковой отступ. Сама панель ввода
            // стоит без него: у `ChatVoiceComposer` уже есть свой, и два
            // подряд сжимали карточку (владелец 20.11.2026: «на всю ширину»).
            VStack(spacing: TFSpacing.sm) {
            if chat.isAssistantOnly, let error = composerSession.modelChoice.errorText {
                Text(error).tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if replacementGoalID != nil, workMode == .goal {
                Text("Замена текущей цели: введи новый текст и подтверди отправку.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
            if let sendError {
                Text(sendError)
                    .tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let attachmentError = attachments.error {
                Text(attachmentError)
                    .tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let refreshError {
                HStack(spacing: TFSpacing.sm) {
                    Text(refreshError)
                        .tfText(.meta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TFButton("Обновить", icon: "arrow.clockwise", variant: .outline) {
                        Task { await reloadHistory() }
                    }
                }
            }
            // Беда догрузки вверх живёт в своём слоте: она мельче, чем
            // «история не прочиталась», и не должна её подменять.
            if let olderPageError {
                HStack(spacing: TFSpacing.sm) {
                    Text(olderPageError)
                        .tfText(.meta)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Совет без кнопки — ложная инструкция: своего обновления
                    // у этой беды нет, лента не тянется вниз.
                    TFButton("Обновить", icon: "arrow.clockwise", variant: .outline) {
                        Task { await reloadHistory() }
                    }
                }
            }
            // Вложения, ожидающие отправки.
            if !attachments.pending.isEmpty {
                HStack {
                    ForEach(attachments.pending) { attachment in
                        Label(attachment.fileName, systemImage: "paperclip")
                            .lineLimit(1)
                        Button { attachments.remove(id: attachment.id) } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Убрать вложение")
                    }
                }
            }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerInputAccessoriesHeight = $0 }
            .padding(.bottom, composerInputAccessoriesHeight > 0 ? TFSpacing.sm : 0)
            if isReadOnlyDirectRoom {
                // Личка двух ролей: владелец читает, пишет — в личной комнате роли.
                Text("Личная переписка ролей — только чтение")
                    .tfText(.action)
                    .foregroundStyle(Color.tfDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, TFSpacing.md)
                    .accessibilityIdentifier("chat.readOnlyDirect")
            } else {
                // Общая панель ввода: рост поля,
                // отправка по Enter, голос с расшифровкой в черновик, меню
                // вложений и режим работы. Своего поля у v1 нет.
                ChatVoiceComposer(
                    text: $draft,
                    placeholder: "Сообщение",
                    canSendText: canSend,
                    onAttachmentSource: presentAttachmentSource,
                    onSendText: send,
                    workMode: chat.hasOwnSettings ? $workMode : nil,
                    goalManagedMode: replacementGoalID == nil ? chatGoal?.managedMode : nil,
                    availableModes: RoleChatWorkMode.available(in: chat),
                    v1Controls: ChatComposerV1Controls(
                        fraction: composerContextFraction,
                        context: composerSession.controls.contexts[composerSession.contextRoleID(for: chat)],
                        onOpenContext: {
                            isContextSheetOpen = true
                            Task { await loadRateWindows(force: true) }
                        },
                        keyboardVisible: keyboardUp || composerFocused
                    ),
                    workflows: chatWorkflows ?? [],
                    workflowSelection: workflowSelectionBinding,
                    workflowSaving: workflowSaving || workflowLoading,
                    onReloadWorkflows: canConfigureWorkflows ? { Task { await loadChatWorkflows() } } : nil,
                    operationConfirmation: operationConfirmationBinding,
                    operationConfirmationSaving: operationConfirmationSaving,
                    workSettingsError: workSettingsError,
                    availableHeight: composerAvailableHeight,
                    focus: $composerFocused
                )
            }
        }
        .padding(.top, TFSpacing.sm)
        .padding(.bottom, TFSpacing.xs)
        .fileImporter(isPresented: $isFileImporterPresented, allowedContentTypes: [.item]) { result in
            handleFileImport(result)
        }
        .photosPicker(isPresented: $isPhotoPickerPresented, selection: $photoPickerItem, matching: .images)
        .onChange(of: photoPickerItem) { _, item in
            guard let item else { return }
            photoPickerItem = nil
            Task { @MainActor in await attachments.uploadPhoto(item, api: api) }
        }
        .fullScreenCover(isPresented: $isCameraPresented) {
            CameraCaptureView(
                onCapture: { image in
                    isCameraPresented = false
                    Task { @MainActor in await attachments.uploadCameraImage(image, api: api) }
                },
                onCancel: { isCameraPresented = false }
            )
            .ignoresSafeArea()
        }
        .tfPromptSheet(isPresented: $confirmsGoalReplacement, title: "Заменить текущую цель?",
                       message: "Новая цель будет отправлена вместо текущей.", showsCloseButton: false) {
            [TFPromptSheetRow("Заменить цель", icon: "target", isDestructive: true) {
                guard workMode == .goal, let id = replacementGoalID else { return }
                send(replacingGoalID: id)
            }]
        }
        .tfPromptSheet(isPresented: $confirmsGoalDismissal, title: "Убрать цель из чата?",
                       message: "Исходное сообщение и результаты останутся. Связанный чек-лист закроется.",
                       showsCloseButton: false) {
            [TFPromptSheetRow("Убрать цель", icon: "x", isDestructive: true) {
                guard let id = goalToDismiss else { return }
                goalToDismiss = nil
                dismissGoal(id)
            }]
        }
        .onChange(of: workMode) { _, mode in
            if mode != .goal { replacementGoalID = nil }
            UserDefaults.standard.set(
                mode.rawValue,
                forKey: ChatV1ComposerPolicy.modeStorageKey(createdBy: chat.createdBy, chatID: chat.id))
        }
        .onChange(of: chat.members.map(\.id)) { _, _ in
            workMode = ChatV1ComposerPolicy.clampedMode(
                workMode,
                hasOwnSettings: chat.hasOwnSettings,
                available: RoleChatWorkMode.available(in: chat))
        }
    }

    /// Годен ли ввод к отправке: правило экрана — `ChatV1ComposerPolicy`,
    /// второе такое же не пишется.
    private var canSend: Bool {
        !workflowSaving && !operationConfirmationSaving && !composerSession.workspaceChoice.environmentSelectionPending
            && (buzzClient != nil || composerSession.modelIsReadyToSend(in: chat))
            && ChatV1ComposerPolicy.canSend(
                text: draft,
                attachmentCount: attachments.count,
                isSending: isSending,
                isUploading: attachments.isUploading)
    }

    /// Ветка от сохранённой строки: режим inherited — ветка получает снимок
    /// родительской сессии до точки ответвления.
    private var forkAction: ((String) -> Void)? {
        guard session.currentUser?.role == .owner, !isReadOnlyDirectRoom else { return nil }
        return { messageID in Task { await openBranch(from: messageID) } }
    }
    private var promptLibraryNeedsAddress: Bool {
        chat.members.count > 2 || chat.composerRoleKeys.count > 1
    }

    private var promptLibraryRoles: [ChatPromptLibraryRole] {
        chat.members.compactMap { member in
            guard let key = member.composerRoleKey else { return nil }
            // Явное обращение должно поддерживаться серверным синтаксисом @role.
            guard !promptLibraryNeedsAddress ||
                key.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil
            else { return nil }
            return ChatPromptLibraryRole(id: member.id, key: key, title: member.name)
        }
    }

    private var composerContextFraction: Double? {
        let roles = chat.members.filter { $0.composerRoleKey != nil }
        guard roles.count == 1 else { return nil }
        return composerSession.controls.contexts[roles[0].id]?.fraction
    }
    private func openBranch(from messageID: String) async {
        guard !isBranching else { return }
        isBranching = true
        defer { isBranching = false }
        do {
            let branch = try await api.createChatBranch(chatID: chat.id, messageID: messageID, contextMode: "inherited")
            openRoute?(.roleChat(id: branch.id))
        } catch {
            branchError = error.localizedDescription
        }
    }

    /// Личка двух ролей без владельца — только чтение (как у прежнего экрана).
    private var isReadOnlyDirectRoom: Bool {
        ChatV1ComposerPolicy.isReadOnly(
            roomKind: chat.roomKind,
            memberIDs: chat.members.map(\.id),
            currentUserID: session.currentUser?.id)
    }

    /// «@» предлагает только участников: в чате из двух человек подсказка не
    /// нужна, владельца в списке нет.
    private var mentionCandidates: [RoleChatMember] {
        chat.members.count > 2 ? chat.mentionMembers(excluding: session.currentUser?.id) : []
    }

    private var typedMentionCandidates: [RoleChatMember] {
        guard let query = ChatV1ComposerPolicy.mentionQuery(in: draft)?.lowercased() else { return [] }
        guard !query.isEmpty else { return mentionCandidates }
        let matching = mentionCandidates.filter { $0.name.lowercased().contains(query) }
        return matching.filter { $0.name.lowercased().hasPrefix(query) }
            + matching.filter { !$0.name.lowercased().hasPrefix(query) }
    }

    private var mentionSuggestions: some View {
        TFCard(padding: 0, surface: .card, radius: nil) {
            VStack(spacing: 0) {
                ForEach(typedMentionCandidates) { member in
                    Button {
                        draft = ChatV1ComposerPolicy.insertingMention(member.name, into: draft)
                        composerFocused = true
                    } label: {
                        HStack(spacing: TFSpacing.md) {
                            RoleMemberAvatar(member: member, size: .md)
                            Text(member.name).tfText(.body).foregroundStyle(Color.tfText)
                            Spacer()
                        }
                        .padding(.horizontal, TFSpacing.lg)
                        .padding(.vertical, TFSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Вложения

    private func presentAttachmentSource(_ source: ChatAttachmentSource) {
        switch source {
        case .photo: isPhotoPickerPresented = true
        case .file: isFileImporterPresented = true
        case .camera: isCameraPresented = true
        }
    }

    /// Файл из «Файлов»: загрузка живёт со своим состоянием в
    /// `ChatV1Attachments` — экран только передаёт выбранный файл.
    private func handleFileImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        Task { @MainActor in await attachments.uploadFile(at: url, api: api) }
    }

    // MARK: - Действия

    /// Отправка значения одноразового секретного ввода: только этот чат.
    private var secretInputEndpoint: SecretInputEndpoint? {
        guard buzzClient == nil else { return nil }
        let chatID = chat.id
        guard !chatID.isEmpty else { return nil }
        return SecretInputEndpoint(chatID: chatID,
            status: { try await api.secretInputStatus(chatID: chatID, requestID: $0) },
            retry: { try await api.retrySecretInput(chatID: chatID, requestID: $0) }
        ) { requestID, value, confirmed in
            try await api.submitSecretInput(chatID: chatID, requestID: requestID, values: value, confirmed: confirmed)
        }
    }

    /// Серверное действие интеграции: тот же чат, тот же APIClient.
    private var actionFormEndpoint: ActionFormEndpoint? {
        guard buzzClient == nil else { return nil }
        let chatID = chat.id
        guard !chatID.isEmpty else { return nil }
        return ActionFormEndpoint(
            load: { id in try await api.integrationAction(chatID: chatID, actionID: id) }
        ) { id, requestID, operation, revision, fields in
            try await api.executeIntegrationAction(chatID: chatID, actionID: id, requestID: requestID,
                                                   operation: operation, revision: revision, fields: fields)
        }
    }

    /// Отправка из формы и кнопок ленты — обычная реплика владельца в этот
    /// чат. Нового маршрута нет: тот же `sendRoleChatMessage`, что у композера.
    private var formEndpoint: FormEndpoint? {
        guard buzzClient == nil else { return nil }
        let chatID = chat.id
        guard !chatID.isEmpty else { return nil }
        return FormEndpoint(chatID: chatID) { text in
            _ = try await api.sendRoleChatMessage(chatID: chatID, text: text, mode: .work)
        }
    }

    /// Контекст отметок одного сообщения: семя из истории и прежний вызов
    /// отметки (`APIClient.setRoleChatChecklistItem`) как отправка. Ничего
    /// нового на сервере: тот же ключ виджета, тот же ответ `checklist_state`.
    /// Отметку ставит любой участник чата — отдельного ограничения нет.
    private func checklistContext(messageID: String) -> ChecklistSyncContext? {
        guard buzzClient == nil else { return nil }
        let chatID = chat.id
        guard !chatID.isEmpty, !messageID.isEmpty else { return nil }
        return checklist.context(chatID: chatID, messageID: messageID) { item in
            try await api.setRoleChatChecklistItem(chatID: chatID, messageID: messageID, item: item)
        }
    }

    /// Одно наблюдение базы на всю ленту: сохранённые строки и черновики
    /// приходят вместе, в порядке строк. Своего слияния у экрана нет — иначе
    /// порядок снова решался бы правилами на телефоне.
    ///
    /// Окно наблюдения — страница истории и растёт на прочитанную страницу
    /// вверх (`loadOlderPage`), поэтому история, написанная в базу пачкой 200,
    /// видна целиком, а не последними 30 строками.
    private func watchFeed() {
        #if DEBUG
        NSLog("[ChatV1Feed] start chat=%@ limit=%d", chat.id, feedWindowLimit)
        #endif
        feedTask?.cancel()
        let observation = feedDatabase.v1FeedUpdates(chatID: chat.id, limit: feedWindowLimit)
        let chatID = chat.id
        let roleMemberIDs = roleMemberIDs
        feedReadFailed = false
        feedTask = Task { @MainActor in
            await ChatV1FeedObservation.run(observation, onSnapshot: { rows in
                feedReadFailed = false
                // Дельта одной строки: неизменные байты не декодируются,
                // список объектов не переприсваивается (§4.5).
                feedProjection.apply(
                    rows,
                    chatID: chatID,
                    roleMemberIDs: roleMemberIDs
                ) { messageID, states in
                    checklist.applyHistory(messageID: messageID, states: states)
                }
                #if DEBUG
                NSLog("[ChatV1Feed] snapshot chat=%@ input=%d projected=%d cancelled=%d", chatID, rows.count, feedProjection.rows.count, Task.isCancelled ? 1 : 0)
                #endif
                // Черновики идут в конце, поэтому первая строка без
                // черновика — самая старая на экране.
                oldestSequence = rows.first { !$0.isDraft }?.sequence
                feedSnapshotReceived = true
                if let id = turnAnchor.rowID {
                    turnAnchor.requestPositionIfPresent(feedProjection.rows.contains { $0.messageID == id })
                }
            }, onFailure: {
                feedReadFailed = true
                #if DEBUG
                NSLog("[ChatV1Feed] subscription unavailable chat=%@", chatID)
                #endif
            })
        }
    }

    /// Страница старше текущего окна. Читается база, а не память: курсор —
    /// `sequence` самой старой показанной строки.
    ///
    /// Когда под курсором в базе пусто, это ещё не конец истории: в базу
    /// кладут только то, что из неё пришло, а первая страница — 200 строк.
    /// Если сервер в ответе на первую страницу сказал `has_more`, старше окна
    /// строки на сервере ЕСТЬ, и страница забирается курсом `before:`.
    /// Признак «сервер говорит, что старше есть» — состояние экрана, не база:
    /// он про полноту сервера, а не про строку базы, и после перезагрузки
    /// приходит заново вместе с первой страницей.
    ///
    /// Пришли строки — окно наблюдения растёт на их число, и они появляются
    /// над видимой частью тем же источником, что и вся лента. Конец истории —
    /// только явное «старше нет» от сервера.
    private func loadOlderPage() async {
        guard ChatV1FeedWindow.shouldRequestOlder(hasOlder: hasOlderInStore, isLoading: isLoadingOlder),
              let cursor = oldestSequence else { return }
        // Этот курсор уже дал пустую страницу: второй раз не просим, но
        // историю не закрываем — её закрывает только слово сервера.
        guard stalledOlderCursor != cursor else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        // Страница читается через `v1OlderMessages`: сырой payload
        // декодируется проекцией, а не старым читателем `messages`.
        // Сбой чтения базы — не «страница пустая»: не знаем ничего и
        // состояние не трогаем (`olderOutcome(readFailed:)`).
        let local = await olderPage(before: cursor)
        var older = local ?? []
        var readFailed = local == nil
        if !readFailed, older.isEmpty, ChatV1FeedWindow.shouldAskServer(serverHasOlder: serverHasOlder) {
            // Страница пишется в базу тем же путём, что и первая (§4.1), и
            // показывается наблюдением, а не напрямую.
            do {
                let facts: ChatV1OlderPage.Facts
                if let buzzClient {
                    let page = try await api.buzzRoleChatHistory(
                        buzzClient, chatID: chat.id, before: cursor, limit: ChatV1HistoryLoading.pageSize)
                    try Task.checkCancellation()
                    facts = try ChatV1OlderPage.save(
                        page: page.data, hasMore: page.hasMore, chatID: chat.id, store: feedDatabase)
                } else {
                    facts = try await ChatV1HistoryLoading.loadOlderAndSave(
                        chatID: chat.id, before: cursor, api: api, store: feedDatabase)
                }
                // Признак от сервера может прийти пустым (`nil`) — тогда
                // прежнее знание не затираем: `nil` не значит «старше нет».
                serverHasOlder = facts.hasMore ?? serverHasOlder
            } catch {
                // Тело страницы не разобралось — это дефект контракта, а не
                // сеть: оставляем след, иначе он исчезнет бесследно.
                if error is ChatV1OlderPage.PageError {
                    olderPageError = "Страница истории не разобралась. При следующей прокрутке вверх запросим ещё раз."
                }
                // Сеть отвалилась: это НЕ «истории больше нет», следующая
                // прокрутка спросит снова.
                return
            }
            // Тем же курсором: страница легла в базу и она уже старше него.
            let reread = await olderPage(before: cursor)
            older = reread ?? []
            readFailed = reread == nil
        }
        switch ChatV1FeedWindow.olderOutcome(
            readFailed: readFailed,
            locallyEmpty: older.isEmpty,
            serverAnswerKnown: serverAnswerKnown,
            serverHasOlder: serverHasOlder
        ) {
        case .unknown:
            return
        case .ended:
            olderPageError = nil
            hasOlderInStore = false
        case .stalled:
            // Достижимо, когда сервер строки прислал, а в базе их не видно:
            // молча вешать курсор нельзя, иначе догрузка тихо умрёт.
            stalledOlderCursor = cursor
            olderPageError = "Сервер отдал страницу старше, но в базе её не видно. Обновите ленту кнопкой."
        case .extend:
            stalledOlderCursor = nil
            olderPageError = nil
            feedWindowLimit = ChatV1FeedWindow.grown(window: feedWindowLimit, by: older.count)
            watchFeed()
        }
    }

    /// Страница базы старше курсора читателем ленты. `nil` — прочитать не
    /// удалось: это не «страница пустая», и выводить из этого конец истории
    /// нельзя (границу решает `ChatV1FeedWindow.olderOutcome`).
    private func olderPage(before cursor: Int) async -> [LocalStore.FeedRow]? {
        do {
            return try await feedDatabase.v1OlderMessages(
                chatID: chat.id,
                beforeSequence: cursor,
                limit: ChatV1FeedWindow.pageSize
            )
        } catch {
            return nil
        }
    }

    /// Подписка на новый поток. Сигнал возобновления нужен только для
    /// освежения сохранённого вопроса; текст хода идёт по контракту v1.
    private func subscribe() {
        guard observer == nil else { return }
        observer = realtime.addChatObserver(chatID: chat.id, includeGlobal: true) { event in
            Task { @MainActor in
                switch event {
                case let .roleChatV1Event(_, _, event):
                    // Событие уходит в хранилище и в базу; экран увидит текст
                    // из наблюдения базы, а не из памяти.
                    store.apply(event)
                    if event.type == .messageStart { awaitingServerStart = false }
                    // Снимок не держит очередь живых событий: иначе шаги ждут
                    // страницу истории, пока ход уже идёт.
                    if !store.recoveryMessageIDs.isEmpty {
                        Task { await recoverSnapshots() }
                    }
                case let .roleChatMessage(chatID, message):
                    // Сохранение строки обслуживает SyncEngine; здесь обновляем
                    // замер контекста. План перечитывается по своему событию
                    // (`chromeSignal` → `.workPlan`), а не на каждое сообщение:
                    // было `workPlanRevision += 1` на строку, и каждое
                    // сообщение тянуло GET work-plans (аудит 19.11.2026).
                    if chatID == chat.id, let message {
                        if let question = message.question {
                            let snapshot = composerQuestionSnapshot ?? .init(pending: nil)
                            let next = snapshot.afterLiveMessage(
                                .init(messageID: message.id, question: question),
                                excluding: submittedQuestionIDs,
                                canAnswer: !isReadOnlyDirectRoom && session.currentUser?.role == .owner
                            )
                            if next != snapshot {
                                // A GET started before this committed event may still be in flight.
                                composerStatusRequestID = UUID()
                                composerQuestionSnapshot = next
                            }
                            scheduleComposerQuestionReload()
                        }
                        await adoptArrivedRow(message)
                    }
                    if buzzClient == nil, chat.hasOwnSettings { await composerSession.controls.load(chat: chat) }
                case let .chatQuickReplies(notice):
                    guard notice.chatID == chat.id else { break }
                    Task { await adoptQuickReplies(notice) }
                case let .roleChatLiveInterrupt(interrupt):
                    // Ответ со «Входящих» не меняет курсор старой строки.
                    // Освежаем именно её; пауза может закончиться и без ответа.
                    guard interrupt.chatID == chat.id else { break }
                    scheduleComposerQuestionReload()
                    if interrupt.kind == .resume,
                       !submittedQuestionIDs.contains(interrupt.questionID),
                       let pending = feedProjection.openQuestions.first(where: { $0.question.id == interrupt.questionID }) {
                        await refreshAnsweredQuestion(messageID: pending.messageID)
                    }
                case .unknown(let type, let raw):
                    let payloadChatID: String?
                    if case .object(let fields) = raw {
                        payloadChatID = fields["chat_id"]?.stringValue
                    } else {
                        payloadChatID = nil
                    }
                    switch ChatV1ComposerPolicy.chromeSignal(
                        eventType: type, payloadChatID: payloadChatID, chatID: chat.id
                    ) {
                    case .reloadStatus:
                        scheduleComposerQuestionReload()
                    case .reloadGoal:
                        await reloadChatGoal()
                    case .workPlan:
                        // Единственный случай, когда план перечитывается: сервер
                        // сам сказал, что план изменился.
                        workPlanEvent = raw
                        workPlanRevision += 1
                    case nil:
                        break
                    }
                case .chatSecretInputsChanged:
                    await refreshPendingSecretInput()
                case .connected:
                    // Even the first handshake seen by this view can be a
                    // reconnection: do not skip it because subscription started
                    // when the app socket was already open. Supersede any slow
                    // entry refresh and restore the active answer first.
                    await refreshConnectedRoom(reconnect: true)
                default:
                    break
                }
            }
        }
    }

    private func refreshConnectedRoom(reconnect: Bool) async {
        await roomRefresh.run(snapshot: {
            // Re-entry restores the typed live message and server clock in
            // one request; existing content is displayed, not replayed.
            await syncWorkStart(includeV1: true)
        }, history: {
            _ = await reloadHistory()
        }, extras: {
            if reconnect {
                await refreshPendingSecretInput()
                guard !Task.isCancelled else { return }
                await reloadComposerStatus()
                guard !Task.isCancelled else { return }
                await reloadChatGoal()
            }
            guard !Task.isCancelled else { return }
            await loadRateWindows(force: true)
        })
    }

    /// Отметить комнату прочитанной до последнего сообщения в ленте. Повторно
    /// для того же сообщения запрос не шлём.
    private func markRoomRead() async {
        guard buzzClient == nil else { return }
        guard let last = feedProjection.rows.last?.messageID, last != markedReadMessageID else { return }
        if (try? await api.markRoleChatRead(id: chat.id)) != nil { markedReadMessageID = last }
    }

    @discardableResult
    private func reloadHistory() async -> Bool {
        let reloadID = UUID()
        historyReloadID = reloadID
        isLoadingHistory = true
        defer { if historyReloadID == reloadID { isLoadingHistory = false } }
        do {
            // Страница истории пишется в базу, а не отдаётся ленте напрямую:
            // у ленты один источник (§4.1).
            let hasMore: Bool?
            if let buzzClient {
                let page = try await api.buzzRoleChatHistory(
                    buzzClient, chatID: chat.id, limit: ChatV1HistoryLoading.pageSize)
                try Task.checkCancellation()
                try feedDatabase.upsertMessages(chatID: chat.id, payload: page.data)
                buzzHistoryCursor = max(buzzHistoryCursor ?? 0, page.cursor)
                hasMore = page.hasMore
            } else {
                hasMore = try await ChatV1HistoryLoading.loadAndSave(
                    chatID: chat.id, api: api, store: feedDatabase)
            }
            guard !Task.isCancelled, historyReloadID == reloadID else { return false }
            // Признак «старше окна ещё есть» приходит с первой страницей:
            // длинный чат догружается курсом `before:`, а не считается
            // закончившимся на 200 строках.
            serverHasOlder = hasMore
            serverAnswerKnown = true
            hasOlderInStore = true
            stalledOlderCursor = nil
            olderPageError = nil
            historyFailed = false
            refreshError = nil
            return true
        } catch {
            guard !Task.isCancelled, historyReloadID == reloadID else { return false }
            historyFailed = true
            // Новый факт важнее прежнего: повторно упавшее «Обновить» не
            // должно оставлять старый текст ошибки.
            refreshError = "Лента не обновилась: история не прочиталась. Нажмите «Обновить»."
            return false
        }
    }

    /// Сигнал не содержит переписки и не использует общий сокет, история
    /// читается только после изменения или восстановления соединения.
    private func observeBuzzChanges(_ client: BuzzPrivateChatClient) async {
        var eventCursor: String?
        var failures = 0
        while !Task.isCancelled {
            do {
                let event = try await api.buzzRoleChatChanges(client, chatID: chat.id, after: eventCursor)
                try Task.checkCancellation()
                if event.changed {
                    if let after = buzzHistoryCursor, eventCursor != nil {
                        let page = try await api.buzzRoleChatHistory(
                            client, chatID: chat.id, after: after, limit: ChatV1HistoryLoading.pageSize)
                        try Task.checkCancellation()
                        try feedDatabase.upsertMessages(chatID: chat.id, payload: page.data)
                        buzzHistoryCursor = max(after, page.cursor)
                        if page.hasMore { _ = await reloadHistory() }
                    } else {
                        guard await reloadHistory() else { throw BuzzPrivateError.invalidResponse }
                    }
                    await reloadComposerStatus()
                }
                eventCursor = event.cursor
                failures = 0
            } catch BuzzPrivateError.unlockRequired {
                return
            } catch {
                guard !Task.isCancelled, failures < 3 else { return }
                failures += 1
                do { try await Task.sleep(for: .seconds(failures * 2)) }
                catch { return }
                eventCursor = nil
            }
        }
    }

    /// Снимки, которых ждёт хранилище. Сеть — дело экрана, разбор — ядра:
    /// здесь только чтение сохранённой строки и запись её в базу.
    /// Не нашли или не прочитали — хранилище получит факт, а не догадку.
    private func recoverSnapshots() async {
        let ids = store.recoveryMessageIDs.union(unrecoveredMessageIDs)
        for messageID in ids where !recovering.contains(messageID) {
            await recoverSnapshot(messageID)
        }
    }

    private func recoverSnapshot(_ messageID: String) async {
        recovering.insert(messageID)
        defer { recovering.remove(messageID) }
        // Требование снимка и закрывшийся ход закрываются одной строкой, но
        // отказ у них разный: без строки снимок показать нечего, а закрывшемуся
        // ходу строку ещё пришлют.
        let needsSnapshot = store.requiresSnapshot(messageID)
        let isStreaming = store.message(id: messageID)?.status == .streaming
        if needsSnapshot, store.message(id: messageID)?.status != .complete {
            let live: LiveActivityEnvelope? = try? await api.request(
                .get, "/threads/\(chat.id)/live-activity", query: [URLQueryItem(name: "include_v1", value: "1")], timeout: 10, caching: false)
            if restoreLiveMessages(live).contains(messageID) { return }
        }
        do {
            let limit = ChatV1HistoryLoading.recoveryPageLimit(
                needsSnapshot: needsSnapshot, isStreaming: isStreaming)
            let row = try await ChatV1HistoryLoading.savedRow(
                messageID: messageID, chatID: chat.id, api: api,
                pageData: { try await api.roleChatMessagesPage(id: chat.id, limit: limit).data })
            if let row {
                // Восстановленная строка обязана попасть в базу: иначе
                // перезапуск вернул бы обрывок черновика.
                try store.commitSaved(row, messageID: messageID)
            } else if needsSnapshot {
                // Сообщения нет в истории: строка не появится никогда,
                // поэтому это отказ, а не ожидание.
                store.failSnapshot(for: messageID)
            } else {
                // Строки ещё нет: её принесёт `chat:new`, а не повторный
                // запрос на каждое следующее событие.
                store.dropClosed(messageID)
            }
        } catch {
            if needsSnapshot { store.failSnapshot(for: messageID) } else { store.dropClosed(messageID) }
        }
    }

    /// Пришедшую строку — в базу, вместо черновика живого ответа: черновик
    /// закрывается сохранённой строкой в одной транзакции (`commitSaved`).
    /// Так ответ роли встаёт на серверный номер сразу, а не после перезахода.
    ///
    /// Карточка обращения переписывается на месте с тем же `id`: вопрос в
    /// очереди → ответ получен. Прежняя комната показывала это сразу (строка
    /// заменялась в памяти); лента v1 читается только из базы, поэтому такой
    /// повторный `chat:new` кладётся в базу, и карточка перерисовывается
    /// по своей строке (владелец 19.11.2026).
    private func adoptArrivedRow(_ message: RoleChatMessage) async {
        let messageID = message.id
        // Живой ответ ещё пишется: его строку заберём по концу хода, иначе
        // записанный черновик вернулся бы в конец ленты.
        if let status = store.message(id: messageID)?.status, status == .streaming { return }
        let isDraft = (try? feedDatabase.v1Drafts(chatID: chat.id))?
            .contains(where: { $0.messageID == messageID }) ?? false
        // Только то, что ждёт замены: своё сообщение владельца уже легло
        // номером ответа на отправку, чужие строки пишет история и SyncEngine.
        // Обновлять базу нужно и для строк, которые сервер переписывает в той
        // же строке: обращение роли к роли и чип памяти.
        let rewritesInPlace = message.coordination != nil || message.memoryUpdate != nil || message.question != nil
        guard isDraft || rewritesInPlace else { return }
        do {
            guard let row = try await ChatV1HistoryLoading.savedTailRow(
                messageID: messageID, chatID: chat.id, api: api)
            else { return }
            try store.commitSaved(row, messageID: messageID)
        } catch {
            // Порядок догонит обычный путь: страница истории и SyncEngine.
        }
    }

    /// Сервер добавил быстрые варианты к уже видимому ответу. Обычная
    /// синхронизация смотрит после общего курсора, поэтому читаем ровно эту
    /// строку через её порядковый номер, не опрашивая историю.
    private func adoptQuickReplies(_ notice: ChatQuickRepliesNotice) async {
        do {
            let page = try await api.roleChatMessagesPage(id: chat.id, after: notice.after, limit: 1)
            guard !Task.isCancelled,
                  let row = ChatV1HistoryLoading.rawRow(messageID: notice.messageID, pageData: page.data),
                  ChatV1ComposerMessage.decode(row)?.quickReplies?.isEmpty == false
            else { return }
            try store.commitSaved(row, messageID: notice.messageID)
        } catch {
            // Следующее обычное чтение строки получит варианты из истории.
        }
    }

    /// Карточка вопроса после ответа: только эта строка из хвоста, не окно
    /// в 200 сообщений. Живой ход из-за перечитки не ждёт.
    private func refreshAnsweredQuestion(messageID: String) async {
        do {
            if let row = try await ChatV1HistoryLoading.savedTailRow(
                messageID: messageID, chatID: chat.id, api: api)
            {
                try store.commitSaved(row, messageID: messageID)
                return
            }
        } catch {}
        Task {
            guard let row = try? await ChatV1HistoryLoading.savedRow(
                messageID: messageID, chatID: chat.id, api: api)
            else { return }
            try? store.commitSaved(row, messageID: messageID)
        }
    }

    /// Пилюля над полем: ошибка или 404 — частей «отложено» и «работают» нет.
    /// Чек-лист родителя (владелец 20.11.2026): пока владелец в личном чате
    /// роли, в пилюле план этой роли; планы её субагентов видны в их чатах.
    /// Групповой чат — как раньше, все планы.
    private func ownRolePlans(_ plans: [ChatWorkPlan]) -> [ChatWorkPlan] {
        guard chat.hasOwnSettings else { return plans }
        let owner = composerSession.contextRoleID(for: chat)
        return plans.filter { $0.roleID == owner }
    }

    /// Лимиты подписки: их читает сервер у OpenCode Go и отдаёт окнами.
    private func loadRateWindows(force: Bool = false) async {
        guard buzzClient == nil else { return }
        let status: FailoverStatus?
        if force {
            status = try? await api.failoverStatus()
        } else if let cached = api.cachedFailoverStatus() {
            status = cached
        } else {
            status = try? await api.failoverStatus()
        }
        guard let status else { return }
        let activeProvider = composerSession.modelChoice.selected?
            .split(separator: "/", maxSplits: 1).first.map(String.init)
        let quotas = status.quotas ?? []
        let preferred = activeProvider.flatMap { p in
            quotas.first { $0.provider == p || (p == "opencode" && $0.provider == "opencode-go") }
        }
        let fallback = quotas.first { $0.provider == "opencode-go" || $0.provider == "opencode" }
        let chosen = [preferred, fallback].compactMap { $0 }.first { !($0.windows ?? []).isEmpty }
            ?? quotas.first { !($0.windows ?? []).isEmpty }
        let windows = chosen?.windows ?? []
        if rateProvider != chosen?.provider { rateProvider = chosen?.provider }
        let next = windows.map { ChatComposerRateWindow(id: $0.id, percent: $0.percent, resetsAt: $0.resetsAt) }
        if next != rateWindows { rateWindows = next }
    }

    /// Coalesce chat:new, composer_status and interrupt for the same question.
    /// Reconcile the live question with current server status and the other pill sections.
    private func scheduleComposerQuestionReload() {
        guard composerQuestionReloadTask == nil else { return }
        composerQuestionReloadTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            composerQuestionReloadTask = nil
            await reloadComposerStatus()
        }
    }

    private var canConfigureWorkflows: Bool { chat.hasOwnSettings && buzzClient == nil && session.currentUser?.role == .owner }

    private var workflowSelectionBinding: Binding<String?>? {
        guard canConfigureWorkflows, workflowsChatID == chat.id, chatWorkflows != nil else { return nil }
        return Binding(
            get: { chatWorkflows?.first(where: \.enabled)?.id },
            set: { selected in
                guard !workflowSaving, !workflowLoading,
                      let workflows = chatWorkflows else { return }
                let current = workflows.first(where: \.enabled)?.id
                guard current != selected else { return }
                workSettingsError = nil
                workflowSaving = true
                Task { @MainActor in
                    defer { workflowSaving = false }
                    do {
                        // Сервер при включении одного Workflow сам выключает предыдущий.
                        if let selected {
                            try await api.setChatWorkflowEnabled(chatID: chat.id, workflowID: selected, enabled: true)
                        } else if let current {
                            try await api.setChatWorkflowEnabled(chatID: chat.id, workflowID: current, enabled: false)
                        }
                    } catch {
                        workSettingsError = "Не удалось изменить подход к работе. Повтори попытку."
                        sendError = workSettingsError
                    }
                    await loadChatWorkflows()
                }
            }
        )
    }

    private func loadChatWorkflows() async {
        guard canConfigureWorkflows, !workflowLoading else { return }
        workflowLoading = true
        defer { workflowLoading = false }
        do {
            let next = try await api.chatWorkflows(chatID: chat.id)
            guard !Task.isCancelled else { return }
            chatWorkflows = next
            workflowsChatID = chat.id
        } catch {
            guard !Task.isCancelled else { return }
            // Не показываем устаревшую галочку как подтверждённое состояние.
            chatWorkflows = nil
            workflowsChatID = nil
        }
    }

    private var operationConfirmationBinding: Binding<Bool>? {
        guard operationConfirmation?.available == true else { return nil }
        return Binding(
            get: { operationConfirmation?.confirmOperations ?? true },
            set: { enabled in
                guard !operationConfirmationSaving else { return }
                guard operationConfirmation?.confirmOperations != enabled else { return }
                workSettingsError = nil
                operationConfirmationSaving = true
                Task { @MainActor in
                    defer { operationConfirmationSaving = false }
                    do {
                        operationConfirmation = try await api.setChatOperationConfirmation(chatID: chat.id, enabled: enabled)
                    } catch {
                        workSettingsError = "Не удалось изменить режим подтверждений. Повтори попытку."
                        sendError = workSettingsError
                        await loadOperationConfirmation()
                    }
                }
            }
        )
    }

    private func loadOperationConfirmation() async {
        guard chat.hasOwnSettings, buzzClient == nil else {
            operationConfirmation = nil
            return
        }
        let next = try? await api.chatOperationConfirmation(chatID: chat.id)
        guard !Task.isCancelled else { return }
        operationConfirmation = next
    }

    private func reloadComposerStatus() async {
        let requestID = UUID()
        composerStatusRequestID = requestID
        let next: ChatComposerStatus?
        if let buzzClient {
            next = try? await api.buzzRoleChatStatus(buzzClient, chatID: chat.id)
        } else {
            next = try? await api.chatComposerStatus(chatID: chat.id)
        }
        guard let next, !Task.isCancelled, composerStatusRequestID == requestID else { return }
        // Пустой серверный снимок не затирает живой вопрос из ленты:
        // запрос мог уйти до вопроса и вернуться пустым (17.12.2026).
        if next.questionState?.pending == nil,
           let current = composerQuestionSnapshot?.pending,
           feedProjection.openQuestions.contains(where: { $0.question.id == current.question.id }) {
            // Вопрос ещё открыт в ленте — держим живой снимок.
        } else {
            composerQuestionSnapshot = next.questionState
        }
        if next.buzzWork != nil { awaitingServerStart = false }
        if next != composerStatus { composerStatus = next }
    }

    private func reloadComposerStatus(_ fetch: () async throws -> ChatComposerStatus) async {
        let next = (try? await fetch()) ?? .empty
        if next != composerStatus { composerStatus = next }
    }

    private struct LiveActivityEnvelope: Decodable {
        let activity: ChatActivitySnapshot
        let messages_v1: [JSONValue]?
    }

    private func restoreLiveMessages(_ response: LiveActivityEnvelope?) -> Set<String> {
        var restored: Set<String> = []
        for value in response?.messages_v1 ?? [] {
            guard let data = try? JSONEncoder().encode(value),
                  let core = try? NewChatCore.JSONValue.parse(data),
                  let message = ChatMessageV1(json: core),
                  // A delayed response must not recreate a saved row's draft.
                  !feedProjection.rows.contains(where: { $0.messageID == message.messageID && $0.saved != nil }),
                  store.restoreLiveSnapshot(message) else { continue }
            ChatV1FirstResponseTiming.shared.snapshot(message)
            restored.insert(message.messageID)
        }
        return restored
    }

    /// Настоящее начало хода — у сервера. Экран своего времени больше не
    /// придумывает: он показывает ответ сервера и снимает счётчик, когда
    /// работа кончилась.
    private func syncWorkStart(includeV1: Bool = false) async {
        guard buzzClient == nil else { return }
        let query = includeV1 ? [URLQueryItem(name: "include_v1", value: "1")] : []
        let response: LiveActivityEnvelope? = try? await api.request(
            .get, "/threads/\(chat.id)/live-activity", query: query, timeout: 10, caching: false)
        guard !Task.isCancelled, let activity = response?.activity else { return }
        if includeV1 { _ = restoreLiveMessages(response) }
        let next = ChatComposerWorkStatus.turnStart(
            working: activity.working,
            turnID: activity.turnID,
            startedAt: activity.startedAt,
            shownTurnID: workTurnID,
            shownStart: workStartedAt)
        workTurnID = activity.working ? activity.turnID : nil
        if next != workStartedAt { workStartedAt = next }
    }

    private func clearWorkStart() {
        workTurnID = nil
        workStartedAt = nil
    }

    /// Остановить идущий ход. Написанное до остановки сервер кладёт обычным ответом.
    private func stopTurn() async {
        guard !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        do {
            let alreadySending: Int
            if let buzzClient {
                alreadySending = try await api.stopBuzzRoleChat(buzzClient, chatID: chat.id).alreadySending
            } else {
                alreadySending = try await api.stopRoleChatWithStatus(chatID: chat.id).alreadySending
            }
            if alreadySending > 0 { sendError = "Ответ уже передан в Buzz. Его нельзя отозвать кнопкой «Стоп»." }
            if composerStatus.buzzWork != nil { await reloadComposerStatus() }
        } catch { sendError = error.localizedDescription }
    }

    private func dismissComposerKeyboard() {
        composerFocused = false
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @discardableResult
    private func reloadChatGoal() async -> ChatGoal? {
        guard buzzClient == nil else { return nil }
        let reloadID = UUID()
        goalReloadID = reloadID
        do {
            let goal = try await api.roleChatGoal(id: chat.id)
            guard !Task.isCancelled, goalReloadID == reloadID else { return chatGoal }
            chatGoal = goal
            return goal
        } catch {
            // Отсутствие связи не означает, что сохранённая цель исчезла.
            return nil
        }
    }

    private func applyGoalReceipt(messageID: String, raw: Data?) async {
        let receipt = raw.flatMap { try? api.decode(ChatGoalEnvelope.self, from: $0).goal }
        if let receipt, receipt.confirmsSend(messageID: messageID, queued: false) {
            // Подтверждение новее запроса, начатого до POST. Если сокет уже
            // показал последующий статус той же цели, не откатываем его.
            goalReloadID = nil
            if chatGoal?.id != receipt.id || chatGoal?.status == .active {
                chatGoal = receipt
            }
            if workMode == .goal { workMode = .work }
        } else if receipt == nil,
                  let goal = await reloadChatGoal(),
                  goal.confirmsSend(messageID: messageID, queued: false),
                  workMode == .goal {
            workMode = .work
        }
    }

    private func resumeGoal(_ id: String) {
        guard resumingGoalID == nil, dismissingGoalID == nil, !isSending, chatGoal?.id == id,
              chatGoal?.status.canResume == true else { return }
        resumingGoalID = id
        goalResumeError = nil
        Task {
            defer { resumingGoalID = nil }
            do {
                let receipt = try await api.resumeRoleChatGoal(chatID: chat.id, goalID: id)
                if receipt?.id == id, receipt?.status == .active {
                    // Подтверждение относится к тому же ID. Сокет или GET могут
                    // уже показать более свежий статус; не откатываем их.
                    if await reloadChatGoal() == nil, chatGoal?.id == id,
                       chatGoal?.status.canResume == true {
                        goalReloadID = nil
                        chatGoal = receipt
                    }
                } else {
                    _ = await reloadChatGoal()
                    goalResumeError = (id, "Сервер не подтвердил продолжение этой цели.")
                }
            } catch {
                _ = await reloadChatGoal()
                goalResumeError = (id, error.localizedDescription)
            }
        }
    }

    private func requestGoalDismissal(_ id: String) {
        guard chatGoal?.id == id, chatGoal?.status.canDismiss == true,
              dismissingGoalID == nil, resumingGoalID == nil, !isSending else { return }
        goalToDismiss = id
        confirmsGoalDismissal = true
    }

    private func dismissGoal(_ id: String) {
        guard chatGoal?.id == id, chatGoal?.status.canDismiss == true,
              dismissingGoalID == nil, resumingGoalID == nil, !isSending else { return }
        dismissingGoalID = id
        goalResumeError = nil
        Task {
            defer { dismissingGoalID = nil }
            do {
                let remainingGoal = try await api.dismissRoleChatGoal(chatID: chat.id, goalID: id)
                if chatGoal?.id == id {
                    goalReloadID = nil
                    chatGoal = remainingGoal
                }
                if replacementGoalID == id { replacementGoalID = nil }
                workPlanRevision += 1
                await reloadComposerStatus()
                await syncWorkStart()
            } catch {
                _ = await reloadChatGoal()
                sendError = error.localizedDescription
            }
        }
    }

    private func prepareGoalReplacement(_ id: String) {
        guard !isSending, chatGoal?.id == id else { return }
        replacementGoalID = id
        workMode = .goal
        composerFocused = true
    }

    private func send() {
        if workMode == .goal, replacementGoalID != nil {
            guard canSend, !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            confirmsGoalReplacement = true
        } else {
            send(replacingGoalID: nil)
        }
    }

    private func send(replacingGoalID: String?) {
        guard !workflowSaving, !operationConfirmationSaving, !composerSession.workspaceChoice.environmentSelectionPending else {
            sendError = "Дождитесь сохранения настроек композера."
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if buzzClient != nil, (!attachments.idsForSend().isEmpty || replyTarget != nil ||
                              replacingGoalID != nil || text.hasPrefix("/") || text.utf8.count > 2000) {
            sendError = "В закрытом чате пока доступен только обычный текст до 2 000 байт."
            return
        }
        guard !isReadOnlyDirectRoom, ChatV1ComposerPolicy.canSend(
            text: text, attachmentCount: attachments.count,
            isSending: isSending, isUploading: attachments.isUploading) else { return }
        guard buzzClient != nil || composerSession.modelIsReadyToSend(in: chat) else {
            sendError = composerSession.modelChoice.errorText ?? "Дождитесь сохранения настроек сессии."
            return
        }
        let pending = ChatV1Outgoing(
            id: "local-\(UUID().uuidString)", chatID: chat.id, text: text,
            attachmentIDs: attachments.idsForSend(),
            mode: (replacementGoalID == nil && chatGoal?.managedMode != nil ? RoleChatWorkMode.work : workMode).rawValue,
            executionMode: chat.composerExecutionMode.rawValue,
            model: chat.isAssistantOnly ? nil : composerSession.modelChoice.selected,
            replyToMessageID: replyTarget?.messageID,
            userID: session.currentUser?.id, userName: session.currentUser?.name,
            replaceGoalID: replacingGoalID)
        do {
            // До очистки поля и до первого await: только наблюдение базы
            // показывает собственную строку, включая ошибку и повтор.
            try feedDatabase.upsertV1Draft(chatID: chat.id, messageID: pending.id, payload: try pending.payload())
        } catch {
            sendError = "Не удалось сохранить сообщение для отправки. Текст остался в поле."
            return
        }
        replacementGoalID = nil
        draft = ""
        replyTarget = nil
        attachments.removeSent(pending.attachmentIDs)
        attachments.clearError()
        sendError = nil
        isSending = true
        scrollFollower.resume()
        turnAnchor.begin(pending.id)
        Task { await deliver(pending) }
    }

    private func deliver(_ initial: ChatV1Outgoing) async {
        var pending = initial
        var goalReceipt: (messageID: String, raw: Data?)?
        defer { isSending = false }
        pending.failed = false
        do {
            try feedDatabase.upsertV1Draft(chatID: chat.id, messageID: pending.id, payload: try pending.payload())
            if pending.acceptedPayload == nil {
                var raw: Data?
                let message: RoleChatMessage
                if let buzzClient {
                    guard pending.attachmentIDs.isEmpty, pending.replyToMessageID == nil,
                          pending.replaceGoalID == nil else {
                        sendError = "В закрытом чате пока можно отправлять только текст."
                        return
                    }
                    message = try await api.sendBuzzRoleChatMessage(
                        buzzClient, chatID: chat.id, text: pending.text,
                        clientSendID: pending.id, receiveSaved: { raw = $0 })
                } else {
                    ChatV1FirstResponseTiming.shared.outgoing(chatID: chat.id, localID: pending.id)
                    message = try await api.sendRoleChatMessage(
                        chatID: chat.id, text: pending.text, attachmentIDs: pending.attachmentIDs,
                        mode: RoleChatWorkMode(rawValue: pending.mode) ?? .work,
                        executionMode: pending.executionMode.flatMap(ChatExecutionMode.init(rawValue:)),
                        model: pending.model, replyToMessageID: pending.replyToMessageID,
                        replaceGoalID: pending.replaceGoalID,
                        clientSendID: pending.id,
                        receiveSaved: { raw = $0 })
                    ChatV1FirstResponseTiming.shared.outgoing(chatID: chat.id, localID: pending.id,
                                                              savedID: message.id, queued: message.queued == true)
                }
                Task { await composerSession.workspaceChoice.refreshAfterSend() }
                pending.acceptedPayload = raw
                pending.queued = message.queued == true
                awaitingServerStart = composerStatus.buzzWork == nil && !pending.queued && !feedProjection.isWorking
                if pending.mode == RoleChatWorkMode.goal.rawValue, !pending.queued {
                    goalReceipt = (message.id, raw)
                }
                turnAnchor.accept(localID: pending.id, savedID: message.id, queued: pending.queued)
                if let id = turnAnchor.rowID {
                    turnAnchor.requestPositionIfPresent(feedProjection.rows.contains { $0.messageID == id })
                }
                // Сокет мог уже заменить local-id. Не возвращаем его в
                // базу после подтверждённой строки, даже на один кадр.
                if try feedDatabase.v1Drafts(chatID: chat.id).contains(where: { $0.messageID == pending.id }) {
                    try feedDatabase.upsertV1Draft(chatID: chat.id, messageID: pending.id, payload: try pending.payload())
                }
            }
            guard let payload = pending.acceptedPayload else { throw LocalStoreError.unexpectedPayload }
            try feedDatabase.completeV1Outgoing(
                chatID: chat.id, localID: pending.id, payload: payload, queued: pending.queued)
            if let goalReceipt {
                await applyGoalReceipt(messageID: goalReceipt.messageID, raw: goalReceipt.raw)
            }
            if buzzClient != nil || pending.queued || composerStatus.buzzWork != nil { await reloadComposerStatus() }
        } catch {
            awaitingServerStart = false
            if let goalReceipt {
                // POST уже сохранён на сервере; ошибка локальной записи не
                // отменяет цель и не должна возвращать композер в «Цель».
                await applyGoalReceipt(messageID: goalReceipt.messageID, raw: goalReceipt.raw)
            } else if pending.mode == RoleChatWorkMode.goal.rawValue {
                if case APIError.conflict = error {
                    sendError = pending.replaceGoalID == nil
                        ? "В этом чате уже есть активная цель. Она не изменена."
                        : "Текущая цель уже изменилась. Выбери её снова, чтобы заменить."
                    await reloadChatGoal()
                } else {
                    sendError = error.localizedDescription
                }
            }
            // Строка уже пришла сокетом: сетевой timeout не превращает
            // подтверждённую доставку обратно в ошибку с повторным POST.
            if let drafts = try? feedDatabase.v1Drafts(chatID: chat.id),
               !drafts.contains(where: { $0.messageID == pending.id }) { return }
            pending.failed = true
            do {
                try feedDatabase.upsertV1Draft(chatID: chat.id, messageID: pending.id, payload: try pending.payload())
            } catch {
                sendError = "Не удалось обновить состояние отправки. Сообщение сохранено в ленте."
            }
        }
    }
}
