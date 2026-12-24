import SwiftUI

// «Уведомления» — spec/SCREENS-2.md §13, `/notifications`. Список читаю из
// общего `NotificationStore` (Environment) — прогрет при старте приложения
// и живёт по WS-событию `notification:new`, единый источник истины.
//
// Мутации идут через `directoryMarkNotificationRead` /
// `directoryMarkAllNotificationsRead` (`Core/Networking/APIClient+Directory.swift`):
// живые роуты сервера — `PATCH /notifications/:id/read` без тела и
// `POST /notifications/read-all`. После успеха стор перечитывается целиком
// (`load()`): `notifications` — `private(set)`, точечно элемент не поправить.
// `deleteNotification` в Core адресом верен — используется как есть.
struct NotificationsScreen: View {
    @Environment(NotificationStore.self) private var notificationStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(SessionStore.self) private var session

    @State private var route: AppRoute?
    @State private var isMarkingAllRead = false
    @State private var markAllErrorMessage: String?
    @State private var rowErrors: [String: String] = [:]

    @State private var systemState: SystemState?
    @State private var systemStateError: String?
    @State private var isLoadingSystemState = false
    @State private var incidentFilter: IncidentFilter?
    @State private var showsIncidentHistory = false
    @State private var incidentDraft: IncidentDraft?

    private struct IncidentDraft: Identifiable {
        let id: String
        let viewModel: TaskFormViewModel
    }
    @State private var serverStatus = ServerStatusViewModel()
    @State private var isSystemOverviewVisible = false

    /// Какие поломки показать по тапу на счётчик (владелец 14.10.2026:
    /// цифры были некликабельные, провалиться было некуда).
    enum IncidentFilter: String, Identifiable, Hashable {
        case all, fixed, open
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "Поломки"
            case .fixed: "Починено"
            case .open: "Не починено"
            }
        }
    }
    private let apiClient = APIClient()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.sm) {
                TFSectionHeader("Сервер TaskFlow", style: .inbox)
                TFCard(padding: 0, surface: .grouped) {
                    VStack(spacing: 0) {
                        ServerStatusSection(
                            viewModel: serverStatus,
                            monitorsPing: isSystemOverviewVisible && !showsIncidentHistory && incidentFilter == nil && route == nil
                        )
                        if session.currentUser?.role == .owner {
                            TFDivider(inset: ServerStatusSection.rowDividerInset)
                            ServerRestartRow()
                            TFDivider(inset: ServerStatusSection.rowDividerInset)
                            NavigationLink(value: AppRoute.remoteMachines) {
                                TFListRow(icon: "desktopcomputer", iconStyle: .plain, title: "Удалённые машины",
                                          verticalPadding: TFSpacing.xs, chevron: .shown)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("system-remote-machines")
                        }
                        TFDivider(inset: ServerStatusSection.rowDividerInset)
                        TFListRow(icon: "clock.arrow.circlepath", iconStyle: .plain, title: "Сбой TaskFlow",
                                  verticalPadding: TFSpacing.xs) {
                            showsIncidentHistory = true
                        }
                    }
                }
                .hintAnchor(HintAnchorID.systemSummary)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.md)
            .padding(.bottom, TFSpacing.xl)
        }
        .refreshable { await serverStatus.load() }
        .onAppear { isSystemOverviewVisible = true }
        .onDisappear { isSystemOverviewVisible = false }
        .tfScreenBackground()
        .tfNativeHeader("Состояние системы", caps: true)
        .taskCardNavigation(route: $route)
        .navigationDestination(isPresented: $showsIncidentHistory) { incidentHistory }
        .navigationDestination(item: $incidentFilter) { incidentsPage($0) }
        .onChange(of: route) { old, new in
            guard old != nil, new == nil, showsIncidentHistory else { return }
            Task { await loadSystemState() }
        }
        .onChange(of: taskStore.archivedRevision) { _, _ in
            guard showsIncidentHistory else { return }
            Task { await loadSystemState(); await notificationStore.load() }
        }
    }

    private var incidentHistory: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.sm) {
                TFErrorBanner(systemStateError, variant: .inline)
                if isLoadingSystemState && systemState == nil {
                    TFLoading(.block).frame(maxWidth: .infinity)
                } else if systemState != nil {
                    SystemSummaryRows(items: summaryItems) { id in
                        guard let incident = systemState?.incidents.first(where: { $0.id == id }) else { return }
                        openIncident(incident)
                    }
                    .accessibilityIdentifier("system-state.summary")
                }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.md)
            .padding(.bottom, TFSpacing.xl)
        }
        .refreshable { await loadSystemState() }
        .tfScreenBackground()
        .tfNativeHeader("Сбои TaskFlow")
        .tfSheet(item: $incidentDraft, onDismiss: { Task { await loadSystemState() } }) { draft in
            NavigationStack {
                TaskFormScreen(expandingFrom: draft.viewModel)
            }

        }
        .task { await loadSystemState() }
    }

    private var summaryItems: [SystemSummaryItem] {
        SystemSummaryItem.compose(incidents: systemState?.incidents ?? [])
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).tfText(.meta).foregroundStyle(Color.tfSub)
            .padding(.horizontal, TFSpacing.md)
            .padding(.top, TFSpacing.sm)
    }

    private func summaryRow(_ title: String, _ value: String?, tint: Color? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TFListRow(
                title: title,
                trailing: AnyView(
                    Text(value ?? "—").tfText(.row).foregroundStyle(tint ?? Color.tfSub)
                ),
                titleStyle: .row,
                verticalPadding: TFSpacing.sm + 2,
                horizontalPadding: TFSpacing.md,
                chevron: .shown
            )
        }
        .buttonStyle(TFTapRowStyle())
        .accessibilityElement(children: .combine)
    }

    /// Поломки по счётчику: все, починенные или ещё не починенные.
    private func incidentsPage(_ filter: IncidentFilter) -> some View {
        let all = systemState?.incidents ?? []
        let items = switch filter {
        case .all: all
        case .fixed: all.filter(\.fixed)
        case .open: all.filter { !$0.fixed }
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: TFSpacing.sm) {
                if items.isEmpty {
                    Text("Здесь пусто").tfText(.action).foregroundStyle(Color.tfSub)
                        .frame(maxWidth: .infinity).padding(.top, TFSpacing.xl)
                } else {
                    TFCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, incident in
                                incidentRow(incident)
                                if idx < items.count - 1 { TFDivider() }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.top, TFSpacing.md)
        }
        .refreshable { await loadSystemState() }
        .tfScreenBackground()
        .tfNativeHeader(filter.title)
    }

    private func incidentRow(_ incident: SystemState.Incident) -> some View {
        Button {
            openIncident(incident)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(incident.title).tfText(.row).foregroundStyle(Color.tfText)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text(incident.statusLine).tfText(.action)
                    .foregroundStyle(phaseColor(incident.phase))
                if let work = incident.workLine {
                    Text(work).tfText(.meta).foregroundStyle(Color.tfDim)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, TFSpacing.md)
            .padding(.vertical, TFSpacing.sm + 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(TFTapRowStyle())
        .disabled(!incident.opensCard)
    }

    private func phaseColor(_ phase: SystemState.Incident.Phase) -> Color {
        switch phase {
        case .fixed, .working: .tfGreen
        case .waiting: .tfBlue
        case .blocked: .tfOrange
        case .idle: .tfRed
        }
    }

    private var allRead: Bool { notificationStore.notifications.allSatisfy(\.read) }

    /// Владелец 27.09.2026: скрываем системный шум, который дублирует то, что
    /// уже видно в «Активности» или на самой доске задач — тут это только про
    /// то, что рисуется на экране, чтение/бейдж непрочитанных на сервере не
    /// трогаем:
    /// - `auto_diagnostic_card` — авто-создание карточки диагностики
    ///   (`inboxTriageWatcher.ts`), шум при любом сбое на .110;
    /// - `agent_watch` — сторож «висит без проекта/исполнителя», не по делу
    ///   в ленте уведомлений, видно и так на доске;
    /// - `commented` — «X прокомментировал: Y» (`subtasks.ts`/`agent-state.ts`),
    ///   уже видно в живой ленте задачи;
    /// - `agent_state` — «Задача заблокирована/на проверке» и т.п. смена
    ///   статуса, тоже уже видно в живой ленте.
    /// Вердикты и назначения также остаются в ленте активности.
    /// `completed` — владелец 27.09.2026 вернул обратно, показываем как есть.
    private static let hiddenNotificationTypes: Set<String> = [
        "auto_diagnostic_card", "agent_watch", "commented", "agent_state", "reviewed", "assigned",
    ]

    /// Только система (владелец 14.10.2026): «Состояние системы» — про
    /// работу .110, а не про задачи. Уведомление по задаче — одобрил, на
    /// проверке, просрочено, план подготовлен, сторож по задаче — сюда не
    /// идёт: работа видна в «Статистике» и в самой задаче. Поломка остаётся,
    /// хотя у неё есть служебная карточка.
    private var visibleNotifications: [ApiNotification] {
        notificationStore.notifications.filter {
            !Self.hiddenNotificationTypes.contains($0.type) && ($0.taskId == nil || $0.type == "incident")
        }
    }

    // MARK: - Строка уведомления

    private func notificationRow(_ n: ApiNotification) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: TFSpacing.md) {
                avatar(n)

                Button {
                    Task { await open(n) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.text ?? "").tfText(.row).foregroundStyle(Color.tfText)
                        if let title = n.taskTitle, !title.isEmpty {
                            Text(title).tfText(.action).foregroundStyle(Color.tfSub).lineLimit(1)
                        }
                        Text(dateLine(n)).tfText(.meta).foregroundStyle(Color.tfDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TFTapRowStyle())

                HStack(spacing: TFSpacing.xs) {
                    if !n.read {
                        Circle().fill(Color.tfRed).frame(width: 8, height: 8)
                    }
                    Button {
                        Task { await delete(n) }
                    } label: {
                        Image(systemName: "trash").tfTypeFont(size: TFIconSize.sm).foregroundStyle(Color.tfDim)
                            .frame(width: TFHitTarget.min, height: TFHitTarget.min)
                    }
                    .accessibilityLabel("Удалить")
                    .buttonStyle(TFTapScaleStyle())
                }
            }
            if let error = rowErrors[n.id] {
                TFErrorBanner(error, variant: .inline).padding(.leading, 36 + TFSpacing.md)
            }
        }
        .padding(.horizontal, TFSpacing.md)
        .padding(.vertical, TFSpacing.sm + 2)
    }

    @ViewBuilder
    private func avatar(_ n: ApiNotification) -> some View {
        let hasActor = n.actorId != nil && !(n.actorName ?? "").trimmingCharacters(in: .whitespaces).isEmpty
        if hasActor {
            Circle()
                .fill(n.actorColor.map { Color(hex: $0) } ?? Color(hex: TFHexDefault.unassigned))
                .frame(width: 36, height: 36)
                .overlay {
                    Text(n.actorInitials ?? "?").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.tfPaper)  // design-system-guard: ignore — инициалы в кружке 36 pt, размер привязан к кружку
                }
        } else {
            Circle()
                .fill(Color.tfFixedNeutralRaised)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "gearshape").tfTypeFont(size: 17).foregroundStyle(Color.tfDim)
                }
        }
    }

    private func dateLine(_ n: ApiNotification) -> String {
        guard let date = n.createdAtDate else { return "" }
        return "\(DirectoryDate.relative(date)) · \(DirectoryDate.absolute(date))"
    }

    // MARK: - Действия

    private func open(_ n: ApiNotification) async {
        rowErrors[n.id] = nil
        if !n.read {
            do {
                try await apiClient.directoryMarkNotificationRead(id: n.id)
                await notificationStore.load()
            } catch {
                rowErrors[n.id] = "Не удалось отметить прочитанным"
            }
        }
        guard let taskId = n.taskId else { return }
        // Тап по уведомлению на уже удалённую задачу раньше вёл на мёртвый
        // экран «Задача не найдена» — тупик, владелец 27.09.2026. Проверяем
        // существование перед переходом; если задачи нет — остаёмся в списке
        // и показываем это прямо в строке (там уже сохранено `taskTitle`).
        do {
            _ = try await apiClient.task(id: taskId)
            route = .taskDetail(taskID: taskId)
        } catch {
            rowErrors[n.id] = "Задача удалена или недоступна"
        }
    }

    private func openIncident(_ incident: SystemState.Incident) {
        if let taskID = incident.repairTaskID {
            route = .taskDetail(taskID: taskID)
        } else if incident.canCreateRepairTask {
            incidentDraft = IncidentDraft(id: incident.id, viewModel: TaskFormViewModel(incident: incident))
        }
    }

    private func delete(_ n: ApiNotification) async {
        rowErrors[n.id] = nil
        do {
            try await apiClient.deleteNotification(id: n.id)
            await notificationStore.load()
        } catch {
            rowErrors[n.id] = "Не удалось удалить уведомление"
        }
    }

    private func loadSystemState() async {
        guard !isLoadingSystemState else { return }
        isLoadingSystemState = true
        defer { isLoadingSystemState = false }
        systemStateError = nil
        do {
            systemState = try await apiClient.systemState(from: Calendar.current.startOfDay(for: Date()))
        } catch {
            systemStateError = "Не удалось загрузить сводку сбоев"
        }
    }

    private func markAllRead() async {
        guard !isMarkingAllRead, !allRead else { return }
        isMarkingAllRead = true
        markAllErrorMessage = nil
        defer { isMarkingAllRead = false }
        do {
            try await apiClient.directoryMarkAllNotificationsRead()
            await notificationStore.load()
        } catch {
            markAllErrorMessage = "Не удалось отметить все прочитанными"
        }
    }
}
