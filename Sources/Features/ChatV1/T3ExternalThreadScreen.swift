import SwiftUI
import NewChatCore

/// The external timeline reuses the native message renderer and action groups.
/// The source is T3's visible projected turn items, not TaskFlow's LocalStore.
struct T3ExternalThreadScreen: View {
    let key: T3ThreadKey
    @State private var store: T3ExternalThreadStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AttentionInboxStore.self) private var inbox
    @StateObject private var expansion = RoleFeedExpansion()
    @State private var draft = ""
    @State private var retryText: String?
    @State private var retryID: String?
    @State private var sending = false
    @State private var operationError: String?
    @State private var nearBottom = true
    @State private var scrollDown = 0

    init(key: T3ThreadKey, seed: T3LaunchProjection? = nil) {
        self.key = key
        _store = State(initialValue: T3ExternalThreadStore(key: key, seed: seed))
    }

    private var title: String { store.projection.thread?.title ?? "T3 Code" }
    private var groups: [T3TimelineRow] { T3TimelineRow.group(store.projection.rows) }
    private var canSend: Bool {
        store.canSend && !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.md) {
                    statusHeader
                    if store.projection.historyCursor != nil {
                        TFButton("Загрузить предыдущие сообщения", variant: .secondary,
                                 isEnabled: !store.isLoadingHistory) { Task { await store.loadEarlier() } }
                    }
                    TFErrorBanner(store.historyError)
                    if store.isLoading && store.projection.thread == nil { TFLoading(.block) }
                    ForEach(groups) { row in
                        timelineRow(row)
                    }
                    Color.clear.frame(height: 1).id("t3-thread-bottom")
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.md)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.contentOffset.y - geometry.containerSize.height
                    + geometry.contentInsets.bottom < 80
            } action: { _, value in nearBottom = value }
            .onChange(of: store.projection.cursor) { _, _ in
                if nearBottom { reader.scrollTo("t3-thread-bottom", anchor: .bottom) }
            }
            .onChange(of: scrollDown) { _, _ in
                reader.scrollTo("t3-thread-bottom", anchor: .bottom)
            }
            .chatComposerBar { composer }
        }
        .tfNativeHeader(title)
        .tfScreenBackground()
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
        .onChange(of: store.approvals.map(\.id)) { _, _ in
            Task { await inbox.loadT3Approvals() }
        }
    }

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(store.hostLabel ?? key.hostID)
                .tfText(.caption).foregroundStyle(Color.tfSub)
            if let model = store.projection.thread?.modelSelection?.model {
                Text(model).tfText(.caption).foregroundStyle(Color.tfSub)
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
        VStack(spacing: TFSpacing.sm) {
            ChatComposerPill(
                plans: [], members: [], status: .empty,
                onDeletePlan: nil, onOpenChat: { _ in },
                onSendNow: { _ in }, onRemove: { _ in },
                onStop: store.isConnected && store.stoppingRun == nil && store.projection.activeRun != nil
                    ? { Task { await stop() } } : nil,
                showsScrollDown: !nearBottom, onScrollDown: { scrollDown += 1 },
                isWorking: store.projection.activeRun != nil, questionContent: questionContent)
            TFErrorBanner(operationError)
            if retryText != nil {
                Text("Повторная отправка использует тот же запрос T3.").tfText(.caption).foregroundStyle(Color.tfSub)
                TFButton("Повторить отправку", variant: .glass, isEnabled: store.canSend && !sending) {
                    Task { await send() }
                }
            } else {
                ChatVoiceComposer(text: $draft, placeholder: "Сообщение", canSendText: canSend,
                                  onAttachmentSource: { _ in }, onSendText: { Task { await send() } },
                                  allowsAttachments: false)
                    .disabled(sending || store.projection.thread?.archivedAt != nil)
            }
        }
    }

    private var questionContent: AnyView? {
        guard let approval = store.approvals.first else { return nil }
        return AnyView(T3ExternalApprovalCard(approval: approval,
                                              canRespond: store.isConnected && store.sendingApproval == nil) { decision in
            try await store.respond(approval, decision: decision)
            await inbox.loadT3Approvals()
        })
    }

    @ViewBuilder private func timelineRow(_ row: T3TimelineRow) -> some View {
        if let first = row.items.first {
            let item = first.item
            if row.actions {
                ChatV1MessageRow(message: actionMessage(row))
            } else if item.isMessage {
                let latest = item.messageId.flatMap { store.projection.messages[$0] }
                let owner = item.type == "user_message" && (latest?.createdBy ?? item.createdBy) == "user"
                let role: MessageRoleV1 = item.type == "user_message" ? .user : item.type == "system_message" ? .system : .assistant
                let streaming = latest?.streaming ?? item.streaming ?? false
                let text = store.projection.text(for: item)
                let message = ChatMessageV1(conversationID: key.threadID, messageID: item.messageId ?? item.id,
                                            revision: 1, eventSeq: store.projection.cursor ?? 0,
                                            role: role, status: streaming ? .streaming : .complete,
                                            origin: MessageOriginV1(kind: owner ? .owner : role == .system ? .internal : .legacy,
                                                                    runID: item.runId, inputMessageID: nil),
                                            blocks: [MessageBlockV1(blockID: item.id, revision: 1,
                                                                    status: streaming ? .streaming : .complete, text: text)])
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    if !owner && role != .system {
                        Text(store.providerName(for: item)).tfText(.caption).foregroundStyle(Color.tfSub)
                    }
                    ChatV1MessageRow(message: message, isOwnMessage: owner)
                }
            } else if item.type == "proposed_plan", let markdown = item.markdown {
                ChatV1MessageRow(message: textMessage(item: item, text: markdown))
            } else if item.type == "system_notice", let message = item.message {
                Text(message).tfText(.caption).foregroundStyle(Color.tfSub)
            }
        }
    }

    private func textMessage(item: T3TurnItem, text: String) -> ChatMessageV1 {
        ChatMessageV1(conversationID: key.threadID, messageID: item.id, revision: 1,
                      eventSeq: store.projection.cursor ?? 0, role: .assistant,
                      status: item.streaming == true ? .streaming : .complete,
                      origin: MessageOriginV1(kind: .legacy, runID: item.runId, inputMessageID: nil),
                      blocks: [MessageBlockV1(blockID: item.id, revision: 1,
                                              status: item.streaming == true ? .streaming : .complete, text: text)])
    }

    private func actionMessage(_ row: T3TimelineRow) -> ChatMessageV1 {
        let blocks = row.items.map { projected in
            let item = projected.item
            let state = T3TimelineRow.stepState(item)
            return MessageBlockV1(blockID: item.id, type: "step", revision: 1,
                                  status: state == "running" ? .streaming : .complete,
                                  kind: .step(MessageStepV1(title: T3TimelineRow.stepTitle(item),
                                                            state: state, detail: item.input ?? item.fileName ?? item.prompt,
                                                            output: item.output ?? item.message ?? item.failure?.message)))
        }
        let live = blocks.contains { $0.status == .streaming }
        return ChatMessageV1(conversationID: key.threadID, messageID: row.items.first?.item.id ?? "",
                             revision: 1, eventSeq: store.projection.cursor ?? 0, role: .assistant,
                             status: live ? .streaming : .complete,
                             origin: MessageOriginV1(kind: .legacy, runID: row.items.first?.item.runId, inputMessageID: nil),
                             blocks: blocks)
    }

    private func send() async {
        guard store.canSend, !sending else { return }
        let text = retryText ?? draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf16.count <= 120_000 else { operationError = "Сообщение слишком длинное"; return }
        let id = retryID ?? UUID().uuidString
        retryText = text; retryID = id
        sending = true; operationError = nil
        defer { sending = false }
        do {
            try await store.send(requestID: id, text: text)
            retryText = nil; retryID = nil; draft = ""
        } catch {
            operationError = error.localizedDescription
            if T3Presentation.definitiveRejection(error) { retryText = nil; retryID = nil }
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

/// Visual grouping follows T3's already ordered projection. No new persisted
/// messages, no extra task step lifecycle or execution.
private struct T3TimelineRow: Identifiable {
    let items: [T3ProjectedItem]
    let actions: Bool
    var id: T3ProjectedItem.Key { items[0].id }

    static func group(_ items: [T3ProjectedItem]) -> [Self] {
        var result: [Self] = []
        var run: [T3ProjectedItem] = []
        func flush() {
            if !run.isEmpty { result.append(Self(items: run, actions: true)); run = [] }
        }
        for item in items {
            if actionTypes.contains(item.item.type) { run.append(item) }
            else {
                flush()
                if item.item.isMessage || ["proposed_plan", "system_notice"].contains(item.item.type) {
                    result.append(Self(items: [item], actions: false))
                }
            }
        }
        flush()
        return result
    }

    private static let actionTypes: Set<String> = [
        "command_execution", "file_change", "file_search", "web_search", "dynamic_tool", "subagent", "error", "checkpoint"
    ]

    static func stepTitle(_ item: T3TurnItem) -> String {
        if let title = item.title, !title.isEmpty { return title }
        if let name = item.toolName, !name.isEmpty { return name }
        switch item.type {
        case "command_execution": return "Команда"
        case "file_change": return item.fileName ?? "Изменение файла"
        case "file_search": return "Поиск файлов"
        case "web_search": return "Поиск в интернете"
        case "subagent": return "Вызов агента"
        case "error": return "Ошибка"
        case "checkpoint": return "Контрольная точка"
        default: return item.type
        }
    }

    static func stepState(_ item: T3TurnItem) -> String {
        switch item.status {
        case "running", "pending", "queued", "starting", "waiting": return "running"
        case "failed", "error", "cancelled": return "error"
        default: return "done"
        }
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
