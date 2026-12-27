import SwiftUI

/// The provider icon opens this one catalog for all configured T3 hosts.
struct T3ExternalAgentScreen: View {
    let driver: String
    let legacyRoleIDs: [String]
    @Environment(T3ExternalCatalogStore.self) private var catalog

    private var group: T3DriverGroup? { catalog.groups.first { $0.driver == driver } }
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
                            workingDirectory: entry.thread.worktreePath, showsSessionDetails: true)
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

/// Configure the exact T3 project, host and provider before the first send.
/// Launch does not create local TaskFlow rooms or arbitrary worktrees.
struct T3ExternalNewThreadScreen: View {
    let driver: String
    @Environment(\.openRoute) private var openRoute
    @Environment(T3ExternalCatalogStore.self) private var catalog
    @State private var hostID: String?
    @State private var projectID: String?
    @State private var worktreePath: String?
    @State private var providerID: String?
    @State private var modelID: String?
    @State private var title = "Новый тред"
    @State private var draft = ""
    @State private var launchError: String?
    @State private var pending: T3LaunchInput?
    @State private var pendingHost: T3Host?
    @State private var sending = false
    private let api = APIClient()

    private var matchingHosts: [T3HostCatalog] {
        catalog.hosts.filter { host in host.providers.contains { $0.driver == driver && $0.acceptsLaunch } }
    }
    private var host: T3HostCatalog? { matchingHosts.first { $0.host.id == hostID } }
    private var project: T3Project? { host?.shell?.projects.first { $0.id == projectID && $0.archivedAt == nil } }
    private var providers: [T3Provider] { host?.providers.filter { $0.driver == driver && $0.acceptsLaunch } ?? [] }
    private var worktrees: [String] {
        guard let project, let shell = host?.shell else { return [] }
        let candidates = (shell.threads + shell.archivedThreads).filter { $0.projectId == project.id && $0.deletedAt == nil }
            .compactMap(\.worktreePath).filter { $0 != project.workspaceRoot && !$0.isEmpty }
        return Array(Set(candidates)).sorted()
    }
    private var provider: T3Provider? { providers.first { $0.id == providerID } }
    private var model: T3Provider.Model? { provider?.models.first { $0.id == modelID } }
    private var canLaunch: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (pending != nil || (host?.error == nil && project != nil && provider != nil && model != nil
                                   && (worktreePath == nil || worktrees.contains(worktreePath ?? ""))))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: TFSpacing.xl) {
                Text("Что будем создавать?")
                    .tfTypeFont(size: 22, weight: .medium)
                    .foregroundStyle(Color.tfText)
                    .padding(.top, TFSpacing.xl)
                VStack(spacing: TFSpacing.sm) {
                    Menu {
                        ForEach(matchingHosts, id: \.host.id) { entry in
                            Button(entry.host.label) { selectHost(entry.host.id) }
                                .disabled(entry.error != nil || entry.shell == nil)
                        }
                    } label: { choice(host?.host.label ?? "Выбрать машину", icon: "desktopcomputer") }
                    Menu {
                        ForEach(host?.shell?.projects.filter { $0.archivedAt == nil } ?? []) { item in
                            Button(item.title + " · " + item.workspaceRoot) { projectID = item.id; worktreePath = nil }
                        }
                    } label: { choice(project?.title ?? "Выбрать рабочую папку", icon: "folder") }
                        .disabled(host == nil)
                    if let project {
                        if !worktrees.isEmpty {
                            Menu {
                                Button("Корень проекта") { worktreePath = nil }
                                ForEach(worktrees, id: \.self) { path in Button(path) { worktreePath = path } }
                            } label: { choice(worktreePath ?? "Корень проекта", icon: "folder") }
                        }
                        Text(worktreePath ?? project.workspaceRoot).tfText(.caption)
                            .foregroundStyle(Color.tfSub).textSelection(.enabled)
                    }
                    Menu {
                        ForEach(providers) { entry in
                            Button(entry.displayName) {
                                providerID = entry.id
                                modelID = nil
                            }
                        }
                    } label: { choice(provider?.displayName ?? "Выбрать агента", icon: "terminal") }
                        .disabled(host == nil)
                    Menu {
                        ForEach(provider?.models ?? []) { entry in
                            Button(entry.name) { modelID = entry.id }
                        }
                    } label: { choice(model?.name ?? "Выбрать модель", icon: "cpu") }
                        .disabled(provider == nil)
                    TFTextField("Название", text: $title, surface: .glass)
                }
                .disabled(pending != nil || sending)
                if catalog.isLoading { TFLoading(.inline) }
                if let error = catalog.error { TFErrorBanner(error, variant: .block) }
                if !catalog.isLoading && matchingHosts.isEmpty {
                    TFErrorBanner("На подключённых машинах нет доступного агента этого типа.", variant: .block)
                }
                if pending == nil, let launchError { TFErrorBanner(launchError, variant: .block) }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
        }
        .tfNativeHeader("Новый тред")
        .tfScreenBackground()
        .chatComposerBar {
            VStack(spacing: TFSpacing.sm) {
                if pending != nil {
                    Text("Ответ на запуск не получен. Повтор с тем же идентификатором не создаёт второй тред.")
                        .tfText(.caption).foregroundStyle(Color.tfSub)
                    TFErrorBanner(launchError)
                    TFButton("Повторить запуск", variant: .glass, isEnabled: !sending) { Task { await launch() } }
                } else {
                    ChatVoiceComposer(text: $draft, placeholder: "Сообщение", canSendText: canLaunch,
                                      onAttachmentSource: { _ in }, onSendText: { Task { await launch() } },
                                      allowsAttachments: false)
                        .disabled(sending)
                }
            }
        }
    }

    private func choice(_ label: String, icon: String) -> some View {
        Label(label, systemImage: icon)
            .tfText(.body)
            .foregroundStyle(Color.tfText)
            .frame(minHeight: TFHitTarget.min)
    }

    private func selectHost(_ id: String) {
        hostID = id
        projectID = nil
        worktreePath = nil
        providerID = nil
        modelID = nil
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
            let chosenTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !chosenTitle.isEmpty, chosenTitle.utf16.count <= 512 else { launchError = "Укажите название до 512 символов"; return }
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
            let key = try await api.t3Launch(selectedHost, input: input)
            pending = nil
            pendingHost = nil
            draft = ""
            openRoute?(.t3Thread(hostID: key.hostID, threadID: key.threadID))
        } catch {
            launchError = error.localizedDescription
            // A confirmed request rejection can be corrected; an ambiguous
            // disconnect retains its exact original request ID and inputs.
            if T3Presentation.definitiveRejection(error) { pending = nil; pendingHost = nil }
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
