import SwiftUI

/// Фабрика «маршрут → вью» — spec/INTEGRATION.md, правило 1 и 3: сейчас
/// ветки написанных экранов уже отдают настоящие вью, остальные — заглушку
/// `…ScreenStub`; по мере готовности экрана оркестратор меняет его ветку
/// одной строкой, структуру `switch` трогать не нужно.
@ViewBuilder
func routeDestination(_ route: AppRoute) -> some View {
    switch route {
    case .overview:
        OverviewScreen()
    case .upcoming:
        AttentionScreen()
    case .chat:
        // Вкладка «Чат» ведёт в СПИСОК чатов, а не сразу в открытый чат:
        // сначала меню чатов, потом конкретный чат (владелец 21.09.2026).
        // Каждый чат (роли, Помощник, групповые, проектные) выключает
        // настройку шрифтов: владелец 01.11.2026 просил чаты не трогать.
        RoleChatsScreen().tfChatTypography()
    case .taskDetail:
        // Исторические ссылки не должны открывать упразднённую форму или пустой экран.
        TFEmptyState(
            icon: "archivebox",
            text: "Карточки задач выведены из работы",
            description: "Рабочие процессы теперь находятся в разделе «Фабрики»."
        )
    case .notes:
        NotesScreen()
    case .noteCreate:
        NotesScreen(startsNewNote: true)
    case .noteEditor(let noteID):
        NoteEditorScreen(noteID: noteID)
    case .knowledge:
        NotesScreen()
    case .projectTasks:
        FactoriesScreen()
    case .taskArchive:
        TaskArchiveScreen()
    case .allTasks:
        FactoriesScreen()
    case .activity:
        AIUsageScreen()
    case .routines:
        RoutinesScreen()
    case .notifications:
        NotificationsScreen()
    case .agents:
        AgentsScreen()
    case .roleRunJobs:
        RoleRunJobsScreen()
    case .memory:
        MemoryScreen()
    case .taskflowMemory:
        TaskflowMemoryScreen()
    case .settings:
        SettingsScreen().tfSuppressRedOutline()
    case .hints:
        HintsScreen().tfSuppressRedOutline()
    case .integrations:
        IntegrationsScreen().tfSuppressRedOutline()
    case .fontSettings:
        FontSettingsScreen().tfSuppressRedOutline()
    case .voiceModels:
        VoiceModelsScreen().tfSuppressRedOutline()
    case .secretaryVoicePicker:
        SecretaryVoicePickerScreen().tfSuppressRedOutline()
    case .jevSettings:
        JevSettingsScreen().tfSuppressRedOutline()
    case .memoryObserverSettings:
        MemoryObserverSettingsScreen().tfSuppressRedOutline()
    case .contextSources:
        ContextSourcesScreen().tfSuppressRedOutline()
    case .runtimeProviders:
        RuntimeProvidersScreen().tfSuppressRedOutline()
    case .providerDetail(let providerID):
        ProviderDetailScreen(providerID: providerID).tfSuppressRedOutline()
    case .serverInterventions:
        ServerInterventionsScreen().tfSuppressRedOutline()
    case .serverSettings:
        ServerSettingsScreen().tfSuppressRedOutline()
    case .secrets:
        SecretsScreen().tfSuppressRedOutline()
    case .diagnostics:
        AppDiagnosticsScreen().tfSuppressRedOutline()
    case .roleLoad:
        RoleLoadScreen()
    case .escalationSettings:
        EscalationSettingsScreen().tfSuppressRedOutline()
    case .runtimeStatus:
        RuntimeStatusScreen().tfSuppressRedOutline()
    case .serviceAccounts:
        ServiceAccountsScreen().tfSuppressRedOutline()
    case .remoteMachines:
        RemoteMachinesScreen().tfSuppressRedOutline()
    case .agentProfile(let id):
        AgentProfileScreen(roleID: id)
    case .chatArchive:
        ChatArchiveScreen()
    case .chatRole(let id):
        RoleChatsScreen(openedScope: .role(id)).tfChatTypography()
    case .t3Agent(let driver, let legacyRoleIDs):
        T3ExternalAgentScreen(driver: driver, legacyRoleIDs: legacyRoleIDs).tfChatTypography()
    case .t3NewThread(let driver):
        T3ExternalNewThreadScreen(driver: driver).tfChatTypography()
    case .t3Thread(let hostID, let threadID):
        T3ExternalThreadScreen(key: T3ThreadKey(hostID: hostID, threadID: threadID)).tfChatTypography()
    case .roleChat(let id):
        // Комната грузится по идентификатору: маршрут несёт только id, а
        // состав и последнее сообщение берутся запросом (LOCK-195).
        ChatV1RoomLoader(chatID: id).tfChatTypography()
    case .fileReader(let path, let chatID, let line):
        // Файл из ответа роли: экран рисует серверный ответ, сам ничего не
        // решает (владелец 01.12.2026, «тонкий клиент»).
        ChatFileScreen(path: path, chatID: chatID, line: line)
    }
}
