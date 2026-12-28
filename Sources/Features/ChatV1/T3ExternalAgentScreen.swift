import SwiftUI

/// The provider icon opens this one catalog for all configured T3 hosts.
struct T3ExternalAgentScreen: View {
    let driver: String
    let legacyRoleIDs: [String]
    @Environment(T3ExternalCatalogStore.self) private var catalog

    private var group: T3DriverGroup? { catalog.groups.first { T3Catalog.sameDriver($0.driver, driver) } }
    private var title: String { group?.title ?? T3Catalog.driverName(driver, fallback: driver) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let error = catalog.error { TFErrorBanner(error, variant: .block) }
                if catalog.isLoading && group == nil { TFLoading(.block) }
                ForEach(group?.threads.filter { $0.thread.archivedAt == nil } ?? []) { entry in
                    threadRow(entry)
                }
                let archived = group?.threads.filter { $0.thread.archivedAt != nil } ?? []
                if !archived.isEmpty {
                    TFSectionHeader("Архив T3 Code", style: .caps)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.lg)
                    ForEach(archived) { entry in threadRow(entry) }
                }
                ForEach(catalog.hosts.filter { $0.error != nil }, id: \.host.id) { unavailable in
                    TFErrorBanner(unavailable.host.label + " · " + (unavailable.error ?? ""), variant: .inline)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.vertical, TFSpacing.sm)
                }
                if !catalog.isLoading, (group?.threads ?? []).isEmpty, catalog.error == nil {
                    TFEmptyState(icon: "bubble.left.and.bubble.right",
                                 text: "Нет тредов",
                                 description: "Создайте разговор на одной из подключённых машин.")
                }
                // Do not silently drop preexisting native external role rooms.
                if !legacyRoleIDs.isEmpty {
                    TFSectionHeader("Ранее подключённые чаты", style: .caps)
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.lg)
                    ForEach(legacyRoleIDs, id: \.self) { role in
                        NavigationLink(value: AppRoute.chatRole(id: role)) {
                            ChatListRow(title: title, preview: "Чаты TaskFlow", time: nil, unread: 0, projectName: "TaskFlow")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .task { await catalog.refreshShells() }
        .tfNativeHeader(title)
        .tfScreenBackground()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: AppRoute.t3NewThread(driver: driver)) {
                    Image(systemName: "plus")
                        .accessibilityLabel("Новый тред")
                }
                .hintAnchor(HintAnchorID.t3ExternalThread)
            }
        }
    }

    private func threadRow(_ entry: T3ListedThread) -> some View {
        VStack(spacing: 0) {
            NavigationLink(value: AppRoute.t3Thread(hostID: entry.key.hostID, threadID: entry.key.threadID)) {
                ChatListRow(title: entry.thread.title,
                            preview: entry.thread.latestVisibleMessage?.text ?? "",
                            time: ChatListTime.label(entry.thread.updatedAt),
                            unread: 0, status: status(entry), projectName: entry.host.label,
                            sessionModel: entry.thread.modelSelection?.model,
                            workingDirectory: entry.thread.worktreePath ?? catalog.hosts.first(where: { $0.host.id == entry.host.id })?.shell?.projects.first(where: { $0.id == entry.thread.projectId })?.workspaceRoot, showsSessionDetails: true)
            }
            .buttonStyle(.plain)
            Divider()
        }
    }

    private func status(_ entry: T3ListedThread) -> String {
        if catalog.hosts.first(where: { $0.host.id == entry.host.id })?.error != nil { return "нет связи" }
        if entry.thread.archivedAt != nil { return "архив" }
        if entry.thread.pendingRuntimeRequest != nil { return "нужен ответ" }
        return T3Presentation.status(entry.thread.status)
    }
}

/// New threads are created only by T3. The layout mirrors the native TaskFlow starter.
struct T3ExternalNewThreadScreen: View {
    let driver: String
    @Environment(T3ExternalCatalogStore.self) private var catalog
    @State private var hostID: String?
    @State private var projectID: String?
    @State private var worktreePath: String?
    @State private var providerID: String?
    @State private var modelID: String?
    @State private var draft = ""
    @FocusState private var composerFocused: Bool
    @State private var launchError: String?
    @State private var pending: T3LaunchInput?
    @State private var pendingHost: T3Host?
    @State private var sending = false
    @State private var showsProjects = false
    @State private var showsMachines = false
    /// Тред, созданный из этого окна: первый ход продолжается здесь же.
    @State private var launched: T3LaunchResult?
    private let api = APIClient()

    private var host: T3HostCatalog? { catalog.hosts.first { $0.host.id == hostID } }
    private var projects: [T3Project] { host?.shell?.projects.filter { $0.archivedAt == nil } ?? [] }
    private var project: T3Project? { projects.first { $0.id == projectID } }
    private var providers: [T3Provider] { T3Catalog.launchProviders(host, driver: driver) }
    private var worktrees: [String] {
        guard let project, let shell = host?.shell else { return [] }
        let paths = (shell.threads + shell.archivedThreads).filter { $0.projectId == project.id && $0.deletedAt == nil }
            .compactMap(\.worktreePath).filter { $0 != project.workspaceRoot && !$0.isEmpty }
        return Array(Set(paths)).sorted()
    }
    private var provider: T3Provider? { providers.first { $0.id == providerID } }
    private var model: T3Provider.Model? { provider?.models.first { $0.id == modelID } }
    private var locked: Bool { pending != nil || sending }
    private var availability: T3HostAvailability { host.map { T3Catalog.hostStatus($0, driver: driver) } ?? .loading }
    private var canLaunch: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (pending != nil || (availability == .ready && project != nil && provider != nil && model != nil
                                   && (worktreePath == nil || worktrees.contains(worktreePath ?? ""))))
    }

    var body: some View {
        Group {
            if let launched {
                // Первый ход продолжается в этом же окне: тред открывается на
                // месте стартового экрана, а не новой страницей в корне чата
                // (владелец 28.12.2026).
                T3ExternalThreadScreen(key: launched.key, seed: launched.projection)
                    .tfChatTypography()
            } else {
                starter
            }
        }
    }

    private var starter: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: TFSpacing.xl) {
                VStack(spacing: TFSpacing.xs) {
                    Text(project == nil ? "Что будем создавать?" : "Что будем создавать")
                        .tfTypeFont(size: 22, weight: .medium)
                        .foregroundStyle(Color.tfText).multilineTextAlignment(.center)
                    Button { showsProjects = true } label: {
                        if let project {
                            HStack(spacing: TFSpacing.xs) {
                                Text("в")
                                Text(project.title).underline().lineLimit(1).truncationMode(.middle)
                                Text("?")
                            }
                            .tfTypeFont(size: 22, weight: .medium).foregroundStyle(Color.tfText)
                        } else {
                            Text("Выбрать рабочую папку").underline()
                                .tfTypeFont(size: 19, weight: .medium).foregroundStyle(Color.tfSub)
                        }
                    }
                    .buttonStyle(.plain).frame(minHeight: 44)
                    .disabled(locked || host?.shell == nil)
                    .accessibilityLabel("Рабочая папка: " + (project?.title ?? "не выбрана"))
                    .accessibilityIdentifier("t3.newThread.project")
                }
                Button { showsMachines = true } label: {
                    HStack(spacing: TFSpacing.sm) {
                        Image(systemName: "desktopcomputer")
                        Text(host.map { "на " + $0.host.label } ?? "Выбрать машину").lineLimit(1)
                        Image(systemName: "chevron.right") // design-system-guard: ignore — центральная ссылка
                            .tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                        Circle().fill(availability.indicatorColor).frame(width: 6, height: 6)
                    }
                    .tfText(.body).foregroundStyle(Color.tfSub)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(locked)
                .accessibilityLabel("Машина: " + (host?.host.label ?? "не выбрана"))
                .accessibilityValue(host == nil ? "Не выбрана" : availability.description)
                .accessibilityIdentifier("t3.newThread.machine")
                if catalog.isLoading && catalog.hosts.isEmpty { TFLoading(.inline) }
                if let error = catalog.error { TFErrorBanner(error, variant: .block) }
                if host != nil, availability == .unavailable || availability == .offline {
                    Text(availability.description).tfText(.caption)
                        .foregroundStyle(Color.tfSub).multilineTextAlignment(.center)
                }
                if pending == nil, let launchError { TFErrorBanner(launchError, variant: .block) }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tfNativeHeader("Новый тред").tfScreenBackground()
        .onChange(of: catalog.hosts.map(\.host.id), initial: true) { _, _ in
            if hostID == nil, catalog.hosts.count == 1, let only = catalog.hosts.first {
                selectHost(only.host.id)
            }
            applyDefaults()
        }
        .onChange(of: projects.count) { _, _ in applyDefaults() }
        .onChange(of: providers.count) { _, _ in applyDefaults() }
        .tfSheet(isPresented: $showsProjects) {
            NavigationStack {
                List {
                    Section {
                        ForEach(projects) { item in
                            Button {
                                projectID = item.id
                                worktreePath = nil
                                showsProjects = false
                            } label: {
                                HStack(spacing: TFSpacing.sm) {
                                    Image(systemName: "folder").foregroundStyle(Color.tfSub)
                                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                        Text(item.title).tfText(.body).foregroundStyle(Color.tfText)
                                        Text(item.workspaceRoot).tfText(.caption).foregroundStyle(Color.tfSub)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    if item.id == projectID { Image(systemName: "checkmark").foregroundStyle(Color.tfText) }
                                }
                                .contentShape(Rectangle()).frame(minHeight: TFHitTarget.min)
                            }
                            .buttonStyle(.plain).tfSettingsListRow(background: .clear)
                            .accessibilityAddTraits(item.id == projectID ? .isSelected : [])
                        }
                        if projects.isEmpty {
                            Text("На этой машине нет проектов T3 Code").tfText(.body)
                                .foregroundStyle(Color.tfSub).tfSettingsListRow(background: .clear)
                        }
                    }
                }
                .listStyle(.insetGrouped).scrollContentBackground(.hidden).tfScreenBackground()
                .navigationTitle("Проекты").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Готово") { showsProjects = false } } }
            }
            .presentationDetents([.medium, .large]).presentationDragIndicator(.hidden)
        }
        .navigationDestination(isPresented: $showsMachines) {
            T3EnvironmentPicker(selectedID: hostID, driver: driver) { id in
                selectHost(id)
                showsMachines = false
            }
        }
        .chatComposerBar {
            ChatV1ComposerChrome(focused: composerFocused,
                onAccessoriesHeight: { _ in },
                accessories: {
                    if pending == nil, project != nil { worktreeControl }
                },
                input: {
                    VStack(spacing: TFSpacing.sm) {
                        if pending != nil {
                            Text("Ответ на запуск не получен. Повтор с тем же идентификатором не создаёт второй тред.")
                                .tfText(.caption).foregroundStyle(Color.tfSub)
                            TFErrorBanner(launchError)
                            TFButton("Повторить запуск", variant: .glass, isEnabled: !sending) { Task { await launch() } }
                        } else {
                            ChatVoiceComposer(text: $draft, placeholder: "Спросите что угодно", canSendText: canLaunch,
                                              onAttachmentSource: { _ in }, onSendText: { Task { await launch() } },
                                              focus: $composerFocused, allowsAttachments: false,
                                              externalToolbarControl: AnyView(modelMenu))
                                .disabled(sending)
                        }
                    }
                    .padding(.top, TFSpacing.sm)
                    .padding(.bottom, TFSpacing.xs)
                })
        }
    }

    private var worktreeControl: some View {
        HStack {
            if worktrees.isEmpty { Label("Текущая копия", systemImage: "folder") }
            else {
                Menu {
                    Button { worktreePath = nil } label: {
                        if worktreePath == nil { Label("Текущая копия", systemImage: "checkmark") }
                        else { Text("Текущая копия") }
                    }
                    ForEach(worktrees, id: \.self) { path in
                        Button { worktreePath = path } label: {
                            if worktreePath == path { Label(path, systemImage: "checkmark") }
                            else { Text(path) }
                        }
                    }
                } label: {
                    HStack(spacing: TFSpacing.xs) {
                        Image(systemName: "folder")
                        Text(worktreePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Текущая копия").lineLimit(1)
                        Image(systemName: "chevron.down").tfTypeFont(size: TFIconSize.xs, weight: .semibold)
                    }
                }.buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .tfText(.caption).foregroundStyle(Color.tfSub)
        .padding(.horizontal, TFSpacing.screenHorizontal)
        .accessibilityIdentifier("t3.newThread.worktree").disabled(locked)
    }

    private var modelMenu: some View {
        Menu {
            ForEach(providers) { entry in
                Section(entry.displayName) {
                    ForEach(entry.models) { option in
                        Button {
                            providerID = entry.id
                            modelID = option.id
                        } label: {
                            if providerID == entry.id && modelID == option.id {
                                Label(option.name, systemImage: "checkmark")
                            } else { Text(option.name) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: TFSpacing.xs) {
                T3DriverIcon(driver: driver, side: TFIconSize.md)
                Image(systemName: "chevron.down").tfTypeFont(size: TFIconSize.xs, weight: .semibold)
            }
            .foregroundStyle(Color.tfText).frame(minWidth: TFHitTarget.min, minHeight: TFHitTarget.min)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(providers.isEmpty || locked)
        .accessibilityLabel("Выбрать модель T3")
        .accessibilityValue(model?.name ?? "Модель не выбрана")
        .accessibilityIdentifier("t3.newThread.model")
    }

    private func selectHost(_ id: String) {
        guard hostID != id else { return }
        hostID = id
        projectID = nil
        worktreePath = nil
        providerID = nil
        modelID = nil
        launchError = nil
        applyDefaults()
    }

    /// Выбор по умолчанию — только там, где вариант однозначен: одна папка на
    /// машине, провайдер T3 и его модель по умолчанию. Несколько папок —
    /// выбор остаётся за владельцем.
    private func applyDefaults() {
        if projectID == nil, projects.count == 1 { projectID = projects[0].id }
        if providerID == nil { providerID = providers.first?.id }
        if modelID == nil, let entry = providers.first(where: { $0.id == providerID }) ?? providers.first {
            modelID = (entry.models.first(where: { $0.isDefault == true }) ?? entry.models.first)?.id
        }
    }

    private func launch() async {
        guard !sending else { return }
        let selectedHost: T3Host
        let input: T3LaunchInput
        if let pending, let pendingHost {
            input = pending
            selectedHost = pendingHost
        } else {
            guard canLaunch, let host, let project, let provider, let model else { return }
            let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.utf16.count <= 120_000 else { launchError = "Сообщение слишком длинное"; return }
            let chosenTitle = String((trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Новый тред").prefix(80))
            input = T3LaunchInput(requestId: UUID().uuidString, projectId: project.id, worktreePath: worktreePath,
                                  title: chosenTitle, providerInstanceId: provider.id, model: model.id, text: trimmed)
            selectedHost = host.host
        }
        pending = input
        pendingHost = selectedHost
        sending = true
        launchError = nil
        defer { sending = false }
        do {
            let result = try await api.t3Launch(selectedHost, input: input)
            pending = nil
            pendingHost = nil
            draft = ""
            // Тред открывается на месте этого экрана: первое сообщение видно
            // здесь же, из проекции, которую вернул запуск.
            launched = result
            // Список перечитывает авторитетный снимок T3, даже если событие создания пропущено.
            await catalog.refreshShells(hostID: selectedHost.id)
        } catch {
            launchError = error.localizedDescription
            if T3Presentation.definitiveRejection(error) { pending = nil; pendingHost = nil }
        }
    }
}

private struct T3EnvironmentPicker: View {
    @Environment(T3ExternalCatalogStore.self) private var catalog
    private var hosts: [T3HostCatalog] { catalog.hosts }
    let selectedID: String?
    let driver: String
    let select: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                TFSectionHeader("Подключённые", style: .caps)
                TFCard(padding: 0, surface: .grouped) {
                    VStack(spacing: 0) {
                        ForEach(hosts, id: \.host.id) { item in
                            let state = T3Catalog.hostStatus(item, driver: driver)
                            Button { select(item.host.id) } label: {
                                HStack(spacing: TFSpacing.sm) {
                                    Image(systemName: "desktopcomputer").foregroundStyle(Color.tfSub)
                                        .frame(width: 30)
                                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                        Text(item.host.label).tfText(.body).foregroundStyle(Color.tfText)
                                        HStack(spacing: TFSpacing.xs) {
                                            Circle().fill(state.indicatorColor).frame(width: 6, height: 6)
                                            Text(state.description).tfText(.caption).foregroundStyle(Color.tfSub)
                                        }
                                    }
                                    Spacer()
                                    if selectedID == item.host.id { Image(systemName: "checkmark").foregroundStyle(Color.tfText) }
                                }
                                .padding(TFSpacing.md).frame(minHeight: TFHitTarget.min).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedID == item.host.id ? .isSelected : [])
                            if item.host.id != hosts.last?.host.id { Divider().padding(.leading, TFSpacing.lg) }
                        }
                    }
                }
                if catalog.isLoading && hosts.isEmpty { TFLoading(.inline) }
                else if hosts.isEmpty {
                    TFEmptyState(icon: "desktopcomputer", text: "Нет подключённых машин",
                                 description: "Подключите окружение в T3 Code.")
                }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal).padding(.top, TFSpacing.lg)
        }
        .tfNativeHeader("Окружение").tfScreenBackground()
    }
}

private extension T3HostAvailability {
    var indicatorColor: Color {
        switch self {
        case .ready: Color.tfGreen
        case .unavailable: Color.tfOrange
        case .offline: Color.tfCoral
        case .loading: Color.tfDim
        }
    }
}

enum T3Presentation {
    static func definitiveRejection(_ error: Error) -> Bool {
        guard let apiError = error as? APIError else { return false }
        switch apiError {
        case .routeMissing, .notFound, .forbidden, .unauthorized: return true
        case .server(let status, _): return status == 400
        default: return false
        }
    }

    static func status(_ raw: String) -> String {
        switch raw {
        case "idle": "готов"
        case "preparing", "queued", "starting": "в очереди"
        case "running": "работает"
        case "waiting": "ожидает"
        case "awaiting_approval", "waiting_approval", "blocked": "нужно разрешение"
        case "timed_out": "время истекло"
        case "completed": "завершён"
        case "interrupted", "cancelled": "остановлен"
        case "failed": "ошибка"
        case "rolled_back": "откачен"
        default: raw
        }
    }
}
