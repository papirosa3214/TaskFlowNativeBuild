import SwiftUI

/// The external timeline reuses the native message renderer and action groups.
/// T3 remains the authoritative source; no native database record is created.
struct T3ExternalThreadScreen: View {
    let key: T3ThreadKey
    @State private var store: T3ExternalThreadStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AttentionInboxStore.self) private var inbox
    @Environment(T3ExternalCatalogStore.self) private var catalog
    @StateObject private var expansion = RoleFeedExpansion()
    @State private var draft = ""
    @State private var retryText: String?
    @State private var retryID: String?
    @State private var sending = false
    @State private var operationError: String?
    @Environment(SessionStore.self) private var session
    @FocusState private var composerFocused: Bool
    @State private var feedProjection = ChatV1FeedProjection()
    @State private var scrollFollower = ChatV1ScrollFollower()
    @State private var turnAnchor = ChatV1TurnAnchor()
    @State private var isNearBottomByGeometry = true
    @State private var endMarkerVisible = false
    @State private var scrollDownTick = 0
    @State private var composerAccessoriesHeight: CGFloat = 0
    @State private var chatAvailableHeight: CGFloat = 0
    @State private var showsThreadInfo = false
    @State private var pendingAnchor: PendingAnchor?
    @State private var proposedSelection: T3ConfigureInput?
    @State private var showsSelectionConfirmation = false
    @State private var retrySelection: T3ConfigureInput?

    private struct PendingAnchor {
        let text: String
        let existing: Set<String>
    }

    init(key: T3ThreadKey, seed: T3LaunchProjection? = nil) {
        self.key = key
        let source = T3ExternalThreadStore(key: key, seed: seed)
        _store = State(initialValue: source)
        let feed = ChatV1FeedProjection()
        feed.applyExternal(T3ChatPresentation.project(source.projection, providers: [], ownerName: nil))
        _feedProjection = State(initialValue: feed)
        if seed != nil, let own = feed.rows.first(where: { $0.author?.userID == T3ChatPresentation.ownerID }) {
            var anchor = ChatV1TurnAnchor()
            anchor.begin(own.messageID)
            anchor.requestPositionIfPresent(true)
            _turnAnchor = State(initialValue: anchor)
        }
    }

    private var title: String { store.projection.thread?.title ?? "T3 Code" }
    private var isNearBottom: Bool {
        !scrollFollower.showsDownButton(estimatedNearEnd: isNearBottomByGeometry,
                                        endMarkerVisible: endMarkerVisible)
    }

    private var canSend: Bool {
        store.canSend && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ChatV1ConversationSurface(
            keyboardActive: composerFocused,
            dismissKeyboard: { composerFocused = false },
            onHeight: { chatAvailableHeight = $0 },
            feed: { feed },
            composer: { composer }
        )
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showsThreadInfo = true } label: {
                        Label("Тред T3 Code", systemImage: "info.circle")
                    }
                } label: { Image(systemName: "ellipsis") }
                .accessibilityLabel("Меню треда")
            }
        }
        .tfSheet(isPresented: $showsThreadInfo) {
            NavigationStack {
                ScrollView { statusHeader.padding(TFSpacing.screenHorizontal) }
                    .navigationTitle("Сведения о треде")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .confirmationDialog("Передать тред другому агенту?", isPresented: $showsSelectionConfirmation,
                            titleVisibility: .visible, presenting: proposedSelection) { input in
            Button("Переключить агента") {
                proposedSelection = nil
                Task { await configure(input) }
            }
            Button("Отмена", role: .cancel) { proposedSelection = nil }
        } message: { _ in
            Text("Тред и история останутся на этой машине. T3 Code передаст новому агенту ограниченную часть контекста; внутреннее состояние прежнего провайдера может не перенестись.")
        }
        .environment(\.chatV1FeedExpansion, expansion)
        .environment(\.t3ExternalTimeline, true)
        .environment(\.chatV1ActionDetailLoader, { _, itemID in
            await loadStepDetail(itemID)
        })
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await store.follow()
        }
        .task { await store.loadMetadata() }
        .onAppear { updatePresentation() }
        .onChange(of: store.presentationRevision) { _, _ in updatePresentation() }
        .onChange(of: store.approvals.map(\.id)) { _, _ in
            Task { await inbox.loadT3Approvals() }
        }
    }

    private var feed: some View {
        ChatV1FeedViewport(
            rows: feedProjection.rows,
            turnAnchor: $turnAnchor, scrollFollower: scrollFollower,
            isNearBottomByGeometry: $isNearBottomByGeometry, endMarkerVisible: $endMarkerVisible,
            scrollDownTick: scrollDownTick, composerAccessoriesHeight: composerAccessoriesHeight,
            loadOlderPage: { await store.loadEarlier() },
            header: {
                if store.isLoading && store.projection.thread == nil { TFLoading(.block) }
                if let error = store.historyError {
                    TFErrorBanner(error)
                    TFButton("Повторить загрузку истории", variant: .secondary,
                             isEnabled: !store.isLoadingHistory) { Task { await store.loadEarlier() } }
                }
            },
            rowContent: { row in
                ChatV1ProjectedMessageRow(row: row, currentUserID: T3ChatPresentation.ownerID,
                    feed: feedProjection, isReadOnly: true, isSending: sending,
                    onReply: { _ in }, onRetry: { _ in },
                    stepDetailLoader: { stepID in await loadStepDetail(stepID) })
            },
            footer: {
                TFErrorBanner(store.streamError)
                if store.projection.thread?.archivedAt != nil {
                    Text("Тред в архиве T3 Code · только чтение").tfText(.caption).foregroundStyle(Color.tfSub)
                }
            }
        )
    }

    private func updatePresentation() {
        let incoming = T3ChatPresentation.project(store.projection, providers: store.providers,
                                                  ownerName: session.currentUser?.name)
        feedProjection.applyExternal(incoming)
        // The native anchor starts only after T3 has confirmed the actual
        // new owner row. No optimistic or fabricated server message.
        if let pendingAnchor, let own = incoming.first(where: {
            !pendingAnchor.existing.contains($0.message.messageID) &&
            $0.author?.userID == T3ChatPresentation.ownerID && $0.text == pendingAnchor.text
        }) {
            scrollFollower.resume()
            turnAnchor.begin(own.message.messageID)
            turnAnchor.requestPositionIfPresent(true)
            self.pendingAnchor = nil
        } else if let id = turnAnchor.rowID {
            turnAnchor.requestPositionIfPresent(feedProjection.rows.contains { $0.messageID == id })
        }
    }

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(store.hostLabel ?? key.hostID)
                .tfText(.caption).foregroundStyle(Color.tfSub)
            if let selection = store.projection.thread?.modelSelection {
                let provider = store.providers.first { $0.instanceId == selection.instanceId }
                Text((provider?.displayName ?? selection.instanceId) + " · " + (provider?.models.first { $0.slug == selection.model }?.name ?? selection.model))
                    .tfText(.caption).foregroundStyle(Color.tfSub)
            }
            if let mode = store.projection.thread?.runtimeMode {
                Text(mode == "approval-required" ? "Разрешения: подтверждение требуется" : "Разрешения T3: " + mode)
                    .tfText(.caption).foregroundStyle(Color.tfSub)
            }
            if let mode = store.projection.thread?.interactionMode {
                Text(mode == "default" ? "Режим T3: обычный" : "Режим T3: " + mode)
                    .tfText(.caption).foregroundStyle(Color.tfSub)
            }
            if let directory = store.directory {
                Text(directory).tfText(.caption).foregroundStyle(Color.tfSub).textSelection(.enabled)
            }
            if let run = store.projection.activeRun {
                Text(T3Presentation.status(run.status)).tfText(.caption).foregroundStyle(Color.tfSub)
            }
            if store.projection.thread?.archivedAt != nil {
                Text("Тред в архиве T3 Code · только чтение").tfText(.caption).foregroundStyle(Color.tfSub)
            }
            TFErrorBanner(store.streamError)
        }
    }

    private var composer: some View {
        ChatV1ComposerChrome(focused: composerFocused,
            onAccessoriesHeight: { composerAccessoriesHeight = $0 },
            accessories: {
                VStack(spacing: 0) {
                    ChatComposerPill(
                        plans: [], members: [], status: .empty,
                        onDeletePlan: nil, onOpenChat: { _ in }, onSendNow: { _ in }, onRemove: { _ in },
                        onStop: store.isConnected && store.stoppingRun == nil && store.projection.activeRun != nil
                            ? { Task { await stop() } } : nil,
                        showsScrollDown: !isNearBottom, onScrollDown: { scrollDownTick += 1 },
                        isWorking: store.projection.activeRun != nil,
                        bottomGap: (TFSpacing.xs - 1) / 2,
                        showsPlanTrailingDivider: false,
                        showsWorkingSegment: false,
                        questionContent: questionContent)
                        .padding(.top, TFSpacing.xs)
                    TFErrorBanner(operationError)
                    if store.configurationUncertain {
                        TFButton("Обновить состояние T3", variant: .secondary, isEnabled: !store.isLoading) {
                            Task {
                                do { try await store.refresh(); operationError = nil }
                                catch { operationError = error.localizedDescription }
                                await catalog.refreshShells(hostID: key.hostID)
                            }
                        }
                    }
                }
            },
            input: {
                Group {
                    if retryText != nil {
                        Text("Повторная отправка использует тот же запрос T3.").tfText(.caption).foregroundStyle(Color.tfSub)
                        TFButton("Повторить отправку", variant: .glass, isEnabled: store.canSend && !sending) {
                            Task { await send() }
                        }
                    } else if store.projection.thread?.archivedAt != nil {
                        Text("Тред только для чтения")
                            .tfText(.action).foregroundStyle(Color.tfDim)
                            .frame(maxWidth: .infinity).padding(.vertical, TFSpacing.md)
                    } else {
                        ChatVoiceComposer(text: $draft, placeholder: "Сообщение", canSendText: canSend,
                            onAttachmentSource: { _ in }, onSendText: { Task { await send() } },
                            availableHeight: max(0, chatAvailableHeight - composerAccessoriesHeight
                                - TFSpacing.sm - TFSpacing.xs - (composerFocused ? TFSpacing.xs : 0)),
                            focus: $composerFocused, allowsAttachments: false, externalToolbarControl: AnyView(modelMenu))
                            .disabled(sending)
                    }
                }
                .padding(.top, TFSpacing.sm)
                .padding(.bottom, TFSpacing.xs)
            })
    }

    /// Same model-picker visual language as the T3 starter. All choices belong
    /// to this environment; the machine, thread key, draft and navigation stay put.
    private var modelMenu: some View {
        let selection = store.projection.thread?.modelSelection
        let provider = store.providers.first { $0.instanceId == selection?.instanceId }
        let available = store.providers.filter(\.acceptsLaunch)
        return Menu {
            ForEach(available) { entry in
                Section(entry.displayName) {
                    ForEach(entry.models) { model in
                        Button {
                            chooseSelection(provider: entry, model: model)
                        } label: {
                            if selection?.instanceId == entry.id && selection?.model == model.id {
                                Label(model.name, systemImage: "checkmark")
                            } else { Text(model.name) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: TFSpacing.xs) {
                T3DriverIcon(driver: provider?.driver ?? "unresolved", side: TFIconSize.md)
                Image(systemName: "chevron.down").tfTypeFont(size: TFIconSize.xs, weight: .semibold)
            }
            .foregroundStyle(Color.tfText).frame(minWidth: TFHitTarget.min, minHeight: TFHitTarget.min)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!store.canConfigureSelection || available.isEmpty || sending || retryText != nil)
        .accessibilityLabel("Выбрать агента и модель T3")
        .accessibilityValue(selection.map { (provider?.displayName ?? $0.instanceId) + " · " + $0.model } ?? "Неизвестно")
        .accessibilityIdentifier("t3.thread.model")
    }

    private func chooseSelection(provider: T3Provider, model: T3Provider.Model) {
        guard store.canConfigureSelection, !sending, retryText == nil,
              let candidate = store.projection.configureInput(providerInstanceId: provider.id, model: model.id,
                                                              requestId: UUID().uuidString) else { return }
        let input: T3ConfigureInput
        if let retrySelection,
           store.projection.configureInput(providerInstanceId: provider.id, model: model.id,
                                           requestId: retrySelection.requestId) == retrySelection {
            input = retrySelection
        } else { input = candidate }
        if input.crossesProvider {
            composerFocused = false
            proposedSelection = input
            showsSelectionConfirmation = true
        } else { Task { await configure(input) } }
    }

    private func configure(_ input: T3ConfigureInput) async {
        guard store.canConfigureSelection, !sending, retryText == nil else { return }
        retrySelection = input
        operationError = nil
        do {
            try await store.configure(input)
            retrySelection = nil
        } catch {
            operationError = error.localizedDescription
            if T3Presentation.definitiveRejection(error) { retrySelection = nil }
        }
        await catalog.refreshShells(hostID: key.hostID)
    }

    private var questionContent: AnyView? {
        guard let approval = store.approvals.first else { return nil }
        return AnyView(T3ExternalApprovalCard(approval: approval,
                                              canRespond: store.isConnected && store.sendingApproval == nil) { decision in
            try await store.respond(approval, decision: decision)
            await inbox.loadT3Approvals()
        })
    }

    private func send() async {
        guard store.canSend, !sending else { return }
        let text = retryText ?? draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf16.count <= 120_000 else { operationError = "Сообщение слишком длинное"; return }
        let id = retryID ?? UUID().uuidString
        if pendingAnchor == nil && store.projection.activeRun == nil {
            pendingAnchor = PendingAnchor(text: text, existing: Set(feedProjection.rows.map(\.messageID)))
        }
        retryText = text; retryID = id
        sending = true; operationError = nil
        defer { sending = false }
        do {
            try await store.send(requestID: id, text: text)
            retryText = nil; retryID = nil; draft = ""
        } catch {
            operationError = error.localizedDescription
            if T3Presentation.definitiveRejection(error) { retryText = nil; retryID = nil; pendingAnchor = nil }
        }
    }

    private func stop() async {
        guard let run = store.projection.activeRun else { return }
        do { try await store.stop(runID: run.id) }
        catch { operationError = error.localizedDescription }
    }

    private func loadStepDetail(_ id: String) async -> RoleChatLiveStep? {
        guard let projected = store.projection.rows.first(where: { $0.item.id == id && $0.sourceThreadId == key.threadID }) else { return nil }
        let item = projected.item
        var step = RoleChatLiveStep(id: item.id, tool: T3TimelineRow.stepTitle(item), detail: item.input ?? item.fileName,
                                    status: RoleChatLiveStep.Status(rawValue: T3TimelineRow.stepState(item)) ?? .done)
        step.output = item.output ?? item.message ?? item.failure?.message
        if item.type == "command_execution", item.outputOmitted == true, step.status != .running {
            guard let output = await T3OutputReader.read(key: key, itemID: id) else { return nil }
            step.output = output
        }
        return step
    }
}

private struct T3OutputComplete: Error {}
private actor T3OutputReader {
    private var output = T3CommandOutput()
    private func receive(_ frame: T3CommandOutputFrame) throws {
        guard ["replace", "append"].contains(frame.kind), frame.text != nil,
              frame.truncated != nil, frame.running != nil else { throw APIError.invalidResponse }
        if output.apply(frame) { throw T3OutputComplete() }
    }
    private func result() -> String {
        output.truncated ? "T3: начало вывода было отброшено.\n" + output.text : output.text
    }
    static func read(key: T3ThreadKey, itemID: String) async -> String? {
        let reader = T3OutputReader()
        do {
            try await APIClient().t3CommandOutput(key, itemID: itemID) { frame in
                try await reader.receive(frame)
            }
            return await reader.result()
        } catch is T3OutputComplete { return await reader.result() }
        catch { return nil }
    }
}

private struct T3ExternalTimelineKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var t3ExternalTimeline: Bool {
        get { self[T3ExternalTimelineKey.self] }
        set { self[T3ExternalTimelineKey.self] = newValue }
    }
}
