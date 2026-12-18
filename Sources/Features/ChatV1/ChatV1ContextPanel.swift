import SwiftUI

/// One role's server snapshot. Mutations reuse the existing serialized session actions.
struct ChatV1ContextSheet: View {
    private let chat: RoleChat?
    private let controls: ChatComposerControlStore?
    private let threadID: String?
    private let threadRoleName: String?
    private let onThreadSnapshot: (ChatContextSnapshot) -> Void
    @Environment(\.openRoute) private var openRoute
    @State private var selectedRoleID: String
    @State private var actions: ChatV1RoomSessionActions?
    @State private var threadResources: PureThreadResources?
    @State private var threadResourcesError: String?
    @State private var threadRateWindows: [ChatComposerRateWindow] = []
    @State private var toolOutput: ToolResultArtifactRequest?
    @State private var detent: PresentationDetent = .medium
    /// Окна подписки Go (5ч/7д/мес). Владелец 06.12.2026: перенос из строки
    /// над композером — здесь, рядом с замером контекста.
    var rateWindows: [ChatComposerRateWindow] = []
    /// Выбор модели живёт в этой же шторке (владелец 06.12.2026).
    var modelChoice: ChatModelChoice? = nil
    private struct ModelPickerPresentation: Identifiable {
        let choice: ChatModelChoice
        var id: ObjectIdentifier { ObjectIdentifier(choice) }
    }
    @State private var modelPicker: ModelPickerPresentation?
    private enum QuotaTab: String, CaseIterable {
        case go, codex
        var title: String { self == .go ? "OpenCode Go" : "ChatGPT" }
        var image: String { self == .go ? "QuotaOpenCode" : "QuotaOpenAI" }
        var tint: Color { self == .go ? .tfGreen : .tfBlue }
    }
    private struct CodexQuotaSnapshot: Decodable { let windows: [QuotaWindowState] }
    @State private var quotaTab = QuotaTab.go
    @State private var isConnectingChatGPT = false
    @State private var chatGPTPlanConnected = false
    @State private var chatGPTPlanNotice: String?
    @State private var codexWindows: [ChatComposerRateWindow]?
    @State private var assembly: ChatContextAssembly?
    @State private var assemblyError: String?
    @State private var assemblyLoading = false
    private var selectedWindows: [ChatComposerRateWindow] {
        quotaTab == .go ? (threadID == nil ? rateWindows : threadRateWindows) : (chatGPTPlanConnected ? [] : codexWindows ?? [])
    }


    init(chat: RoleChat, controls: ChatComposerControlStore,
         rateWindows: [ChatComposerRateWindow] = [], modelChoice: ChatModelChoice? = nil,
         refreshHistory: @escaping () async -> Void) {
        self.chat = chat
        self.controls = controls
        threadID = nil
        threadRoleName = nil
        onThreadSnapshot = { _ in }
        self.rateWindows = rateWindows
        self.modelChoice = modelChoice
        let roles = chat.members.filter { $0.composerRoleKey != nil }
        _selectedRoleID = State(initialValue: roles.count == 1 ? roles[0].id : "")
        let api = APIClient()
        _actions = State(initialValue: ChatV1RoomSessionActions(
            newSession: { _ = try await api.newRoleChatSession(chatID: chat.id, roleID: $0) },
            compact: { try await api.compactRoleChatSession(chatID: chat.id, roleID: $0) },
            refreshAfterNewSession: { await refreshHistory(); await controls.load(chat: chat) },
            refreshAfterCompact: { await controls.load(chat: chat) }))
    }
    init(threadID: String, roleID: String, roleName: String,
         onNewSession: @escaping (Int) -> Void,
         onSnapshot: @escaping (ChatContextSnapshot) -> Void) {
        chat = nil
        controls = nil
        self.threadID = threadID
        threadRoleName = roleName
        onThreadSnapshot = onSnapshot
        _selectedRoleID = State(initialValue: roleID)
        let api = APIClient()
        _actions = State(initialValue: ChatV1RoomSessionActions(
            newSession: { _ in
                let historyStart = try await api.startNewPureThreadSession(threadID: threadID)
                onNewSession(historyStart)
            },
            compact: { try await api.compactPureThreadSession(threadID: threadID, roleID: $0) }
        ))
    }

    @State private var showsThreadFiles = false

    private var roles: [RoleChatMember] { chat?.members.filter { $0.composerRoleKey != nil } ?? [] }
    private var snapshot: ChatContextSnapshot? { threadResources?.context ?? controls?.contexts[selectedRoleID] }
    private var compaction: ChatThreadResources.Context.Compaction? {
        guard let snapshot, ["measured", "after_compaction"].contains(snapshot.status) else { return nil }
        return snapshot.compaction
    }
    private var role: RoleChatMember? { roles.first { $0.id == selectedRoleID } }

    var body: some View {
        NavigationStack {
            List {
                if roles.count > 1 {
                    Picker("Роль", selection: $selectedRoleID) {
                        Text("Выберите роль").tag("")
                        ForEach(roles, id: \.id) { Text($0.name).tag($0.id) }
                    }.disabled(actions?.isRunning == true)
                }
                if let modelChoice {
                    Section("Модель") {
                        Button { modelPicker = ModelPickerPresentation(choice: modelChoice) } label: {
                            TFListRow(
                                title: "Модель",
                                trailing: AnyView(
                                    Text(modelChoice.effectiveTitle ?? "не выбрана")
                                        .foregroundStyle(Color.tfSub)
                                        .lineLimit(1)
                                ),
                                verticalPadding: 0,
                                horizontalPadding: 0,
                                chevron: .shown
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(modelChoice.isSaving)
                        .accessibilityIdentifier("context.model.row")
                    }
                }
                if threadID != nil {
                    Button { showsThreadFiles = true } label: {
                        Label("Рабочие файлы", systemImage: "folder")
                    }
                }
                subscriptionQuotaSection
                Section("Окно контекста") {
                    Text(snapshot?.summary ?? (selectedRoleID.isEmpty ? "Выберите роль" : "Нет замера"))
                        .monospacedDigit()
                    if let snapshot, snapshot.fraction != nil {
                        contextGraph(snapshot)
                        if let measuredAt = snapshot.measuredAt {
                            Text("Замер: " + (RoleChatTime.date(measuredAt)?.formatted(date: .abbreviated, time: .shortened) ?? measuredAt))
                                .tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                    }
                }
                Section("Сжатие") {
                    if let compaction, compaction.isConfirmed {
                        if let high = compaction.highTokens { metric("Порог сжатия", high) }
                        if let low = compaction.lowTokens { metric("Цель после сжатия", low) }
                        if let safe = compaction.safeInputTokens { metric("Безопасный ввод", safe) }
                        if let keep = compaction.keepRecentTokens { metric("Сохраняемый хвост", keep) }
                        if let limit = compaction.messageLimit { Text("Также сжимаем после \(limit) сообщений") }
                    } else { Text("Границы сжатия пока неизвестны").foregroundStyle(Color.tfSub) }
                    if let reason = compaction?.reason { Text(reason).tfText(.meta).foregroundStyle(Color.tfSub) }
                }
                Section("Собранный контекст") {
                    if selectedRoleID.isEmpty {
                        Text("Выберите роль").foregroundStyle(Color.tfSub)
                    } else if assemblyLoading {
                        TFLoading(.inline)
                    } else if let assemblyError {
                        Text(assemblyError).foregroundStyle(Color.tfRed)
                    } else if let assembly {
                        if let reason = assembly.reason, !reason.isEmpty {
                            Text(reason).tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                        if assembly.parts.isEmpty {
                            Text("Сборки окна сейчас нет").foregroundStyle(Color.tfSub)
                        } else {
                            ForEach(assembly.parts) { part in
                                NavigationLink {
                                    ScrollView {
                                        Text(part.text.isEmpty ? "Пусто" : part.text)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding()
                                    }
                                    .navigationTitle(part.title)
                                    .navigationBarTitleDisplayMode(.inline)
                                } label: {
                                    HStack {
                                        Text(part.title)
                                        Spacer()
                                        Text(ChatContextSnapshot.compact(part.tokens))
                                            .monospacedDigit()
                                            .foregroundStyle(Color.tfSub)
                                    }
                                }
                                .accessibilityIdentifier("chat.context.assembly.\(part.id)")
                            }
                        }
                    }
                }
                if let snapshot, snapshot.fraction != nil, let breakdown = snapshot.breakdown {
                    Section("Состав · оценка токенов") {
                        ForEach(breakdown.parts) { part in
                            HStack {
                                Circle().fill(ChatContextPalette.color(part.id)).frame(width: 8, height: 8)
                                Text(part.title)
                                Spacer()
                                Text(ChatContextSnapshot.compact(part.tokens)).monospacedDigit().foregroundStyle(Color.tfSub)
                            }
                        }
                    }
                }
                if let threadResources {
                    threadMaterials(threadResources)
                }
                Section {
                    if let roleName = role?.name ?? threadRoleName, let actions {
                        Button {
                            Task {
                                if await actions.run(.compact(roleID: selectedRoleID, roleName: roleName)), threadID != nil {
                                    await refreshContext()
                                    await loadAssembly()
                                }
                            }
                        } label: { Label { Text("Сжать сессию") } icon: { TFActionIcon(name: "minimize-2") } }
                        .disabled(actions.isRunning || (threadID != nil && snapshot?.sessionID == nil))
                        .accessibilityIdentifier("chat.context.compact")
                        Button {
                            Task { await actions.run(.newSession(roleID: selectedRoleID, roleName: roleName)) }
                        } label: { Label { Text("Новая сессия") } icon: { TFActionIcon(name: "rotate-ccw") } }
                        .disabled(actions.isRunning).accessibilityIdentifier("chat.context.newSession")
                    }
                    Button("Обновить замер", systemImage: "arrow.clockwise") {
                        Task {
                            await refreshContext()
                            await loadAssembly()
                        }
                    }
                        .disabled(actions?.isRunning == true).accessibilityIdentifier("chat.context.refresh")
                    if let notice = actions?.errorText ?? actions?.successText { Text(notice).tfText(.meta) }
                    if let error = threadResourcesError ?? controls?.errorText { Text(error).foregroundStyle(Color.tfRed) }
                }
            }
            .navigationTitle("Контекст").navigationBarTitleDisplayMode(.inline)
            .task { await refreshContext() }
            .task {
                guard threadID != nil, let status = try? await APIClient().failoverStatus() else { return }
                threadRateWindows = (status.quotas.first { $0.provider == "opencode-go" || $0.provider == "opencode" }?.windows ?? [])
                    .map { ChatComposerRateWindow(id: $0.id, percent: $0.percent, resetsAt: $0.resetsAt) }
            }
            .task(id: selectedRoleID) { await loadAssembly() }
            .task(id: quotaTab) {
                guard quotaTab == .codex else { return }
                await loadGPTPanel()
            }
        }
        // Первый замер обновляет секции списка. Не привязываем к ним уже
        // открытое окно выбора и сохраняем исходный объект модели на время показа.
        .tfSheet(item: $modelPicker) { presentation in
            ChatModelPickerSheet(choice: presentation.choice)
        }
        .tfSheet(item: $toolOutput) { request in ToolResultArtifactSheet(artifactID: request.id) }
        .tfSheet(isPresented: $showsThreadFiles) {
            if let threadID {
                ChatV1ThreadResourcesSheet(chatID: threadID, section: .files, pureThreadRoleID: selectedRoleID) { _ in }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.hidden)
    }
    private var subscriptionQuotaSection: some View {
        Section {
            if quotaTab == .codex {
                if chatGPTPlanConnected {
                    Text("Подписка ChatGPT подключена").tfText(.body)
                    Link("Открыть лимиты в ChatGPT", destination: URL(string: "https://chatgpt.com/settings/usage")!)
                } else {
                    Button("Войти через ChatGPT") { Task { await connectChatGPTPlan() } }
                        .disabled(isConnectingChatGPT)
                        .accessibilityIdentifier("context.quota.chatgpt.signin")
                }
                if isConnectingChatGPT { TFLoading(.inline) }
                if let chatGPTPlanNotice { Text(chatGPTPlanNotice).tfText(.meta) }
            }
            if selectedWindows.isEmpty && !(quotaTab == .codex && chatGPTPlanConnected) {
                let loading = quotaTab == .codex && codexWindows == nil
                Text(loading ? "Загрузка…" : "Лимиты не получены")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            ForEach(selectedWindows) { window in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(Self.windowTitle(window))
                        Spacer()
                        Text("\(window.percent)%")
                            .monospacedDigit()
                            .foregroundStyle(window.percent >= 100 ? Color.tfOrange : Color.tfSub)
                    }
                    ProgressView(value: window.usedFraction)
                        .tint(window.percent >= 100 ? Color.tfOrange : quotaTab.tint)
                    if let reset = window.resetsAt, let date = RoleChatTime.date(reset) {
                        Text("сброс " + date.formatted(date: .omitted, time: .shortened))
                            .tfText(.meta).foregroundStyle(Color.tfSub)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(quotaTab == .go ? "context.limit.\(window.id)" : "context.limit.codex.\(window.id)")
            }
        } header: {
            HStack(spacing: TFSpacing.xs) {
                Text("Лимиты подписки")
                Spacer(minLength: 0)
                ForEach(QuotaTab.allCases, id: \.self) { tab in
                    Button { quotaTab = tab } label: {
                        Image(tab.image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                            .frame(width: 44, height: 44)
                            .background {
                                if tab == quotaTab {
                                    RoundedRectangle(cornerRadius: 10).fill(Color.tfFixedNeutralRaised)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(tab == quotaTab ? .isSelected : [])
                    .accessibilityIdentifier("context.limit.provider.\(tab.rawValue)")
                }
            }
        }
    }

    private func connectChatGPTPlan() async {
        guard !isConnectingChatGPT else { return }
        isConnectingChatGPT = true
        chatGPTPlanNotice = nil
        defer { isConnectingChatGPT = false }
        do {
            let result = try await ChatGPTPlanSignIn().connect()
            chatGPTPlanConnected = result.connected
            if let count = result.modelCount, count > 0 {
                if let chat { await modelChoice?.refresh(chat: chat) }
                chatGPTPlanNotice = "Выбери модель в группе «ChatGPT · подписка» в этой шторке."
            } else {
                chatGPTPlanNotice = "Вход подтверждён, но каталог подписки недоступен."
            }
        } catch {
            if (error as NSError).domain != "com.apple.AuthenticationServices.WebAuthenticationSession" ||
                (error as NSError).code != 1 {
                chatGPTPlanNotice = error.localizedDescription
            }
        }
    }

    private func loadGPTPanel() async {
        if let plan = try? await ChatGPTPlanSignIn().status(), !Task.isCancelled {
            chatGPTPlanConnected = plan.connected
            if plan.connected { return }
        }
        let api = APIClient()
        let snapshot: CodexQuotaSnapshot? = try? await api.request(
            .get, "/runtime/subscription-quota/codex", timeout: 15, caching: false
        )
        guard !Task.isCancelled else { return }
        codexWindows = snapshot?.windows.map {
            ChatComposerRateWindow(id: $0.id, percent: $0.percent, resetsAt: $0.resetsAt)
        } ?? []
    }

    private func metric(_ title: String, _ value: Int) -> some View {
        HStack { Text(title); Spacer(); Text(ChatContextSnapshot.compact(value)).monospacedDigit().foregroundStyle(Color.tfSub) }
    }
    private func contextGraph(_ snapshot: ChatContextSnapshot) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ChatContextBar(snapshot: snapshot)
                .frame(height: 12)
                .overlay {
                    GeometryReader { geometry in
                        if let window = snapshot.contextWindow, window > 0, compaction?.isConfirmed == true {
                            if let high = compaction?.highTokens {
                                marker(at: high, window: window, width: geometry.size.width).foregroundStyle(Color.tfOrange)
                            }
                            if let low = compaction?.lowTokens {
                                marker(at: low, window: window, width: geometry.size.width).foregroundStyle(Color.tfBlue)
                            }
                        }
                    }.allowsHitTesting(false)
                }
            if compaction?.isConfirmed == true {
                HStack(spacing: TFSpacing.md) {
                    Label { Text("Порог сжатия") } icon: { Circle().fill(Color.tfOrange).frame(width: 6, height: 6) }
                    if compaction?.lowTokens != nil {
                        Label { Text("Цель") } icon: { Circle().fill(Color.tfBlue).frame(width: 6, height: 6) }
                    }
                }.tfText(.meta).foregroundStyle(Color.tfSub)
            }
        }
    }
    /// Подпись окна лимита по-человечески: 5 часов, 7 дней, месяц.
    private static func windowTitle(_ window: ChatComposerRateWindow) -> String {
        switch window.id {
        case "rolling": return "5 часов"
        case "weekly": return "7 дней"
        case "monthly": return "Месяц"
        default: return window.caption
        }
    }

    private func marker(at tokens: Int, window: Int, width: CGFloat) -> some View {
        Rectangle().frame(width: 2, height: 18)
            .offset(x: max(0, min(width - 2, width * Double(tokens) / Double(window))), y: -3)
    }

    private func refreshContext() async {
        if let chat, let controls {
            await controls.load(chat: chat)
            return
        }
        guard let threadID else { return }
        do {
            let resources = try await APIClient().pureThreadResources(threadID: threadID, roleID: selectedRoleID)
            threadResources = resources
            threadResourcesError = nil
            onThreadSnapshot(resources.context)
        } catch {
            threadResourcesError = error.localizedDescription
        }
    }

    @ViewBuilder
    private func threadMaterials(_ resources: PureThreadResources) -> some View {
        if !resources.attachments.isEmpty || !resources.artifacts.isEmpty {
            Section("Вложения и материалы") {
                ForEach(resources.attachments) { item in
                    ChatV1AttachmentPreview(attachment: ApiChatAttachment(id: item.id, fileName: item.name, mime: item.mime, size: item.size))
                }
                ForEach(resources.artifacts) { item in
                    let title = item.title ?? item.path
                    if item.kind == "tool_output" {
                        Button(title) { toolOutput = ToolResultArtifactRequest(id: item.id) }
                    } else {
                        switch ChatMaterialDestination.resolve(item.url ?? item.path, kind: item.kind ?? "artifact") {
                        case .some(.note(let id)): Button(title) { openRoute?(.noteEditor(noteID: id)) }
                        case .some(.task(let id)): Button(title) { openRoute?(.taskDetail(taskID: id)) }
                        case .some(.web(let url)): Link(title, destination: url)
                        default: Text(title)
                        }
                    }
                }
            }
        }
    }

    private func loadAssembly() async {
        guard !selectedRoleID.isEmpty else {
            assembly = nil
            assemblyError = nil
            return
        }
        assemblyLoading = true
        defer { assemblyLoading = false }
        do {
            if let threadID {
                assembly = try await APIClient().pureThreadContextAssembly(threadID: threadID, roleID: selectedRoleID)
            } else if let chat {
                assembly = try await APIClient().chatContextAssembly(chatID: chat.id, roleID: selectedRoleID)
            }
            assemblyError = nil
        } catch {
            assembly = nil
            assemblyError = error.localizedDescription
        }
    }
}
