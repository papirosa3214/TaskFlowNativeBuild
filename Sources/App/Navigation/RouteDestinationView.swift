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
        // Список теперь чистых тредов ChatV1; правило входа и шрифтов сохранено.
        PureThreadsScreen().tfChatTypography()
    case .taskDetail(let taskID):
        // Пуше внутрь NavigationStack, а не лист: свайп вниз здесь не
        // работает, поэтому карточке нужен явный «×» (LOCK-TICKET-PUSH-EXIT).
        TaskFormScreen(taskID: taskID, isPushedInNavigationStack: true)
    case .notes:
        NotesScreen()
    case .noteCreate:
        NotesScreen(startsNewNote: true)
    case .noteEditor(let noteID):
        NoteEditorScreen(noteID: noteID)
    case .knowledge:
        NotesScreen()
    case .projectTasks(let projectID):
        ProjectTasksScreen(projectID: projectID)
    case .taskArchive:
        TaskArchiveScreen()
    case .allTasks:
        ProjectTasksScreen(projectID: nil)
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
        PureThreadsScreen().tfChatTypography()
    case .chatRole(let id):
        PureThreadsScreen().tfChatTypography()
    case .roleChat(let id):
        // Чистый тред грузится по идентификатору: история приходит из
        // `/api/threads/:id/messages`, без комнаты и состава участников.
        PureThreadScreen(threadID: id).tfChatTypography()
    case .pureThread(let id, let roleID):
        PureThreadScreen(threadID: id, preferredRoleID: roleID).tfChatTypography()
    case .fileReader(let path, let chatID, let line):
        // Файл из ответа роли: экран рисует серверный ответ, сам ничего не
        // решает (владелец 01.12.2026, «тонкий клиент»).
        ChatFileScreen(path: path, chatID: chatID, line: line)
    }
}
