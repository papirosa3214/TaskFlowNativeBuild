import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import NewChatCore

private struct PureThreadBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Экран чистого треда ChatV1 (`GET/POST /api/threads/:id/messages`).
/// История и ответ агента приходят с сервера; клиент ничего не решает и не
/// создаёт теневых комнат.
struct PureThreadScreen: View {
    let threadID: String
    let preferredRoleID: String?
    let delegated: Bool

    init(threadID: String, preferredRoleID: String? = nil, delegated: Bool = false) {
        self.threadID = threadID
        self.preferredRoleID = preferredRoleID
        self.delegated = delegated
    }

    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var composerFocused: Bool
    @State private var keyboardUp = false
    @State private var contextSheetRoleID: String?
    @State private var contextSnapshot: ChatContextSnapshot?
    @State private var contextRequestID = UUID()
    @State private var historyStartSequence = 0
    @State private var questionSnapshot: ChatV1ComposerQuestion.Snapshot?
    @State private var questionRequestID = UUID()
    @State private var submittedQuestionIDs: Set<String> = []
    @State private var chatAvailableHeight: CGFloat = 0
    @State private var composerAccessoriesHeight: CGFloat = 0
    @ObservedObject private var speaker = ChatMessageSpeaker.shared
    @State private var messages: [PureThreadMessage] = []
    @State private var threadTitle = "Чат"
    @State private var roles: [RoleProfile] = []
    @State private var selectedRoleID = "u-secretary"
    @State private var draft = ""
    @State private var isLoading = true
    @State private var isLoadingOlder = false
    @State private var hasMore = false
    @State private var isSending = false
    @State private var isStopping = false
    @State private var stopRequested = false
    @State private var errorMessage: String?
    @State private var realtimeObserver = RealtimeObserverSlot<UUID>()
    @State private var liveStates: [String: MessageStateV1] = [:]
    @State private var liveOrder: [String] = []
    @State private var isNearBottom = true
    @State private var scrollDownTick = 0
    @State private var showingRename = false
    @State private var renameTitle = ""
    @State private var showingDelete = false
    @State private var isMutating = false
    @State private var selectingMessageText: SelectableMessageText?
    @State private var attachments = ChatV1Attachments()
    @State private var photoItem: PhotosPickerItem?
    @State private var showingPhotoPicker = false
    @State private var showingCamera = false
    @State private var showingFileImporter = false
    @State private var pendingSecretInputs: [PendingSecretInput] = []
    @State private var openedSecretInput: PendingSecretInput?

    private let client = APIClient()

    private var roleAccounts: [RoleProfile] {
        roles.filter {
            $0.canJoinChat && ($0.runtime ?? "pi") == "pi" && !$0.isExternalAgent
        }
    }

    private var selectedRoleTitle: String {
        roleAccounts.first(where: { $0.accountID == selectedRoleID })?.title ?? "Помощник"
    }

    var body: some View {
        GeometryReader { viewport in
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if hasMore {
                        Button {
                            Task { await loadOlder() }
                        } label: {
                            Text(isLoadingOlder ? "Загружаю…" : "Показать более ранние")
                                .font(TFFont.action)
                                .foregroundStyle(Color.tfSub)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, TFSpacing.xs)
                        }
                        .disabled(isLoadingOlder)
                    }

                    if isLoading && messages.isEmpty {
                        TFLoading(.block)
                            .frame(maxWidth: .infinity)
                            .padding(.top, TFSpacing.xl)
                    } else if delegated, let errorMessage {
                        TFErrorBanner(errorMessage)
                        Button("Повторить") { Task { await load(keepingLiveReplies: true) } }
                    } else if messages.isEmpty && liveReplies.isEmpty {
                        Text(delegated ? "В сессии пока нет сообщений." : "Напишите сообщение — ответит выбранный агент.")
                            .font(TFFont.action)
                            .foregroundStyle(Color.tfSub)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, TFSpacing.xl)
                    }

                    ForEach(messages) { message in
                        bubble(message)
                            .id(message.id)
                    }

                    ForEach(liveReplies) { draft in
                        liveBubble(draft)
                            .id(draft.id)
                    }

                    if isSending && liveReplies.isEmpty {
                        HStack(spacing: TFSpacing.xs) {
                            TFLoading(.inline)
                            Text("\(selectedRoleTitle) отвечает…")
                                .font(TFFont.action)
                                .foregroundStyle(Color.tfSub)
                        }
                        .padding(.vertical, TFSpacing.xs)
                    }
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.vertical, TFSpacing.md)

                Color.clear
                    .frame(height: 1)
                    .background(
                        GeometryReader { marker in
                            Color.clear.preference(
                                key: PureThreadBottomKey.self,
                                value: marker.frame(in: .named("pureThreadScroll")).maxY
                            )
                        }
                    )
            }
            .coordinateSpace(name: "pureThreadScroll")
            .scrollDismissesKeyboard(.interactively)
            .onPreferenceChange(PureThreadBottomKey.self) { bottom in
                isNearBottom = bottom <= viewport.size.height + 100
            }
            .onChange(of: messages.count) { _, _ in
                guard isNearBottom, let last = messages.last?.id else { return }
                withAnimation(TFMotion.standard) {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
            .onChange(of: scrollDownTick) { _, _ in
                guard let last = messages.last?.id else { return }
                withAnimation(TFMotion.standard) {
                    proxy.scrollTo(last, anchor: .bottom)
                }
            }
        }
        }
        .tfScreenBackground()
        .tfNativeHeader(threadTitle)
        .toolbar {
            if !delegated {
                ToolbarItem(placement: .topBarTrailing) { threadMenu }
            }
        }
        .alert("Переименовать чат", isPresented: $showingRename) {
            TextField("Название", text: $renameTitle)
            Button("Сохранить") { Task { await renameThread() } }
            Button("Отмена", role: .cancel) {}
        }
        .alert("Удалить чат?", isPresented: $showingDelete) {
            Button("Удалить", role: .destructive) { Task { await deleteThread() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("История переписки будет удалена.")
        }
        .tfSheet(item: $selectingMessageText) { item in
            SelectableTextSheet(text: item.text, showsDoneButton: false)
        }
        .tfSheet(isPresented: Binding(
            get: { contextSheetRoleID != nil },
            set: { if !$0 { contextSheetRoleID = nil } }
        )) {
            if let roleID = contextSheetRoleID {
                ChatV1ContextSheet(
                    threadID: threadID, roleID: roleID, roleName: selectedRoleTitle,
                    onNewSession: applyNewSession
                ) { snapshot in
                    guard roleID == selectedRoleID, contextSheetRoleID == roleID else { return }
                    contextRequestID = UUID()
                    contextSnapshot = snapshot
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !delegated { composer }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { chatAvailableHeight = $0 }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await attachments.uploadPhoto(item, api: client) }
        }
        .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.item]) { result in
            switch result {
            case .success(let url): Task { await attachments.uploadFile(at: url, api: client) }
            case .failure(let error): attachments.fail(error.localizedDescription)
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraCaptureView(
                onCapture: { image in
                    showingCamera = false
                    Task { await attachments.uploadCameraImage(image, api: client) }
                },
                onCancel: { showingCamera = false }
            )
            .ignoresSafeArea()
        }
        .task {
            subscribe()
            if !delegated {
                await refreshQuestion()
                await refreshSecretInputs()
            }
            await load(keepingLiveReplies: delegated)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    if delegated { await load(keepingLiveReplies: true) }
                    else { await refreshQuestion(); await refreshContext() }
                }
            }
        }
        .task(id: selectedRoleID) {
            guard !delegated else { return }
            contextSnapshot = nil
            await refreshContext()
        }
        .onDisappear {
            realtimeObserver.clear(remove: realtime.removeObserver)
        }
    }

    private var threadMenu: some View {
        Menu {
            Button {
                renameTitle = threadTitle
                showingRename = true
            } label: {
                Label("Переименовать", systemImage: "pencil")
            }
            Button(role: .destructive) {
                showingDelete = true
            } label: {
                Label("Удалить чат", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Действия чата")
        .accessibilityIdentifier("thread.menu")
    }

    private func bubble(_ message: PureThreadMessage) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            if message.isUser { Spacer(minLength: 44) }
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Group {
                    if message.isUser {
                        Text(message.text)
                    } else {
                        savedReply(message)
                    }
                }
                    .font(TFFont.body)
                    .foregroundStyle(Color.tfText)
                    .textSelection(.enabled)
                if !message.attachments.isEmpty {
                    ForEach(message.attachments) { attachment in
                        Label(attachment.fileName, systemImage: "paperclip")
                            .font(TFFont.action)
                            .foregroundStyle(Color.tfSub)
                    }
                }
            }
                .padding(.horizontal, TFSpacing.md)
                .padding(.vertical, TFSpacing.sm)
                .background(
                    message.isUser ? Color.tfFieldDark : Color.tfCard2,
                    in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                )
                .accessibilityIdentifier("thread.message.\(message.id)")
            if !message.isUser { Spacer(minLength: 44) }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.text
            } label: {
                Label("Скопировать текст", systemImage: "doc.on.doc")
            }
            Button {
                speaker.toggle(id: message.id, text: message.text)
            } label: {
                Label(
                    speaker.isSpeaking(message.id) ? "Остановить озвучку" : "Озвучить",
                    systemImage: speaker.isSpeaking(message.id) ? "stop.circle" : "speaker.wave.2"
                )
            }
            Button {
                selectingMessageText = SelectableMessageText(text: message.text)
            } label: {
                Label("Выделить текст", systemImage: "text.cursor")
            }
        }
    }

    @ViewBuilder
    private func savedReply(_ message: PureThreadMessage) -> some View {
        let blocks = message.blocks?.compactMap { value -> MessageBlockV1? in
            guard let data = try? JSONEncoder().encode(value),
                  let json = try? NewChatCore.JSONValue.parse(data) else { return nil }
            return MessageBlockV1(json: json)
        } ?? []
        if blocks.isEmpty {
            RoleReplyMarkdown(text: message.text, isStreaming: false, usesChatTables: false)
        } else {
            replyBlocks(blocks, messageID: message.id, checklist: delegated ? nil : checklistContext(for: message))
        }
    }

    private func checklistContext(for message: PureThreadMessage) -> ChecklistSyncContext {
        let id = threadID
        let messageID = message.id
        return ChecklistSyncContext(chatID: id, messageID: messageID, seed: message.checklistState ?? []) { [client] item in
            try await client.setPureThreadChecklistItem(threadID: id, messageID: messageID, item: item)
        }
    }

    private func replyBlocks(_ blocks: [MessageBlockV1], messageID: String, checklist: ChecklistSyncContext?) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            ForEach(blocks, id: \.blockID) { block in
                switch block.kind {
                case let .text(_, content):
                    let markup = ChatV1ServerMarkup.blocks(
                        block.textBlocks?.jsonText.map { Data($0.utf8) },
                        key: "\(threadID)|\(messageID)|\(block.blockID)|\(block.revision)"
                    )
                    if let markup, let tail = block.textTail {
                        RoleReplyMarkdown(text: content, isStreaming: block.status == .streaming, serverBlocks: markup)
                        if !tail.isEmpty { Text(tail) }
                    } else {
                        RoleReplyMarkdown(
                            text: content,
                            isStreaming: block.status == .streaming,
                            serverBlocks: block.status == .complete ? markup : nil
                        )
                    }
                case let .widget(widget):
                    if let kind = AgentComponentRegistry.kind(for: widget.component),
                       AgentComponentRegistry.drawnWidgetKinds.contains(kind),
                       let json = widget.props.jsonText {
                        ChatWidgetView(json: json, widgetKey: widget.widgetIndex.map { String($0) }, checklist: checklist)
                            .environment(\.tfActionFormEndpoint, checklist == nil ? nil : client.pureThreadActionFormEndpoint(threadID: threadID))
                    }
                case let .html(page):
                    ChatHTMLView(html: page.html, allowsCommands: false)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var liveReplies: [PureThreadLiveDraft] {
        liveOrder.compactMap { id in
            guard let message = liveStates[id]?.message else { return nil }
            return PureThreadLiveDraft(id: id, blocks: message.blocks)
        }
    }

    private func liveBubble(_ draft: PureThreadLiveDraft) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            if draft.blocks.allSatisfy({ $0.format != nil && $0.content.isEmpty }) {
                TFLoading(.inline)
                    .padding(.horizontal, TFSpacing.md)
                    .padding(.vertical, TFSpacing.sm)
            } else {
                replyBlocks(draft.blocks, messageID: draft.id, checklist: nil)
                    .foregroundStyle(Color.tfText)
                    .textSelection(.enabled)
                    .padding(.horizontal, TFSpacing.md)
                    .padding(.vertical, TFSpacing.sm)
                    .background(
                        Color.tfCard2,
                        in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    )
            }
            Spacer(minLength: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("thread.live.\(draft.id)")
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            composerAccessories
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerAccessoriesHeight = $0 }
            inputComposer
        }
        .padding(.top, TFSpacing.sm)
        .padding(.bottom, TFSpacing.xs)
    }

    private var composerAccessories: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            composerPill
            if roleAccounts.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: TFSpacing.xs) {
                        ForEach(roleAccounts, id: \.accountID) { role in
                            if let account = role.accountID {
                                Button {
                                    selectedRoleID = account
                                } label: {
                                    Text(role.title)
                                        .font(TFFont.action)
                                        .foregroundStyle(account == selectedRoleID ? Color.tfText : Color.tfSub)
                                        .padding(.horizontal, TFSpacing.sm)
                                        .padding(.vertical, TFSpacing.xs)
                                        .background(
                                            account == selectedRoleID ? Color.tfOrange.opacity(0.18) : Color.tfCard2,
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Агент: \(role.title)")
                                .accessibilityIdentifier("thread.rolePill.\(account)")
                            }
                        }
                    }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                }
            }
            if let errorMessage {
                HStack(alignment: .top, spacing: TFSpacing.xs) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.tfOrange)
                    Text(errorMessage)
                        .font(TFFont.action)
                        .foregroundStyle(Color.tfSub)
                    Spacer(minLength: 0)
                    Button("Повторить") { Task { await load() } }
                        .font(TFFont.action)
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
            }
            if let error = attachments.error {
                Text(error).tfText(.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
            }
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
                .padding(.horizontal, TFSpacing.screenHorizontal)
            }
        }
    }

    private var inputComposer: some View {
        ChatVoiceComposer(
            text: $draft,
            placeholder: "Сообщение",
            canSendText: canSend,
            onAttachmentSource: { source in
                attachments.clearError()
                switch source {
                case .photo: showingPhotoPicker = true
                case .file: showingFileImporter = true
                case .camera: showingCamera = true
                }
            },
            onSendText: { Task { await send() } },
            v1Controls: ChatComposerV1Controls(
                fraction: contextSnapshot?.fraction,
                context: contextSnapshot,
                onOpenContext: {
                    composerFocused = false
                    contextSheetRoleID = selectedRoleID
                },
                keyboardVisible: keyboardUp || composerFocused
            ),
            availableHeight: chatAvailableHeight > 0
                ? max(0, chatAvailableHeight - composerAccessoriesHeight - TFSpacing.sm - TFSpacing.xs)
                : nil,
            focus: $composerFocused
        )
    }

    private var composerPill: some View {
        ChatComposerPill(
            plans: [], members: [], status: .empty,
            onDeletePlan: nil, onOpenChat: { _ in }, onSendNow: { _ in }, onRemove: { _ in },
            onStop: (isSending || !liveReplies.isEmpty) && !isStopping ? { Task { await stop() } } : nil,
            showsScrollDown: !isNearBottom,
            onScrollDown: { scrollDownTick += 1 },
            bottomGap: (TFSpacing.xs - 1) / 2,
            showsPlanTrailingDivider: false,
            showsWorkingSegment: false,
            onOpenSecretInput: pendingSecretInputs.first.map { request in
                {
                    composerFocused = false
                    openedSecretInput = request
                }
            },
            secretInputContent: expandedSecretInput,
            secretInputMaxHeight: min(250, max(100, chatAvailableHeight * 0.38)),
            onCloseSecretInput: {
                composerFocused = false
                openedSecretInput = nil
                Task { await refreshSecretInputs() }
            },
            questionContent: composerQuestionContent
        )
        .padding(.top, TFSpacing.xs)
        .hintAnchor(HintAnchorID.chatLiveActivity)
    }

    private var expandedSecretInput: AnyView? {
        guard let request = openedSecretInput else { return nil }
        return AnyView(
            SecretFormWidget(data: WidgetData(raw: [
                "secret_request_id": request.id, "title": request.title, "purpose": request.purpose,
                "fields": request.fields.map { ["id": $0.id, "label": $0.label] }
            ]))
            .id(request.id)
            .environment(\.tfSecretInputEndpoint, pureSecretEndpoint)
        )
    }

    private var composerQuestionContent: AnyView? {
        guard let pending = ChatV1ComposerQuestion.pending(
            server: questionSnapshot, history: [], excluding: submittedQuestionIDs, canAnswer: true
        ) else { return nil }
        let id = pending.question.id
        return AnyView(
            ChatV1QuestionCardView(chatID: threadID, question: pending.question, submit: { answers, note in
                do {
                    try await client.answerPureThreadQuestion(threadID: threadID, questionID: id, answers: answers, note: note)
                } catch {
                    await refreshQuestion()
                    throw error
                }
            }) {
                submittedQuestionIDs.insert(id)
                Task {
                    await refreshQuestion()
                    await load(keepingLiveReplies: true)
                }
            }
            .id(id)
        )
    }

    @MainActor
    private func refreshContext() async {
        let roleID = selectedRoleID
        let requestID = UUID()
        contextRequestID = requestID
        guard let snapshot = try? await client.pureThreadContext(threadID: threadID, roleID: roleID),
              !Task.isCancelled, roleID == selectedRoleID, contextRequestID == requestID else { return }
        contextSnapshot = snapshot
    }

    @MainActor
    private func refreshQuestion() async {
        let requestID = UUID()
        questionRequestID = requestID
        guard let snapshot = try? await client.pureThreadComposerQuestion(threadID: threadID),
              questionRequestID == requestID else { return }
        questionSnapshot = snapshot
    }

    private var pureSecretEndpoint: SecretInputEndpoint {
        SecretInputEndpoint(
            chatID: threadID,
            status: { try await client.pureThreadSecretStatus(threadID: threadID, requestID: $0) },
            retry: { try await client.retryPureThreadSecret(threadID: threadID, requestID: $0) }
        ) { requestID, values, confirmed in
            try await client.submitPureThreadSecret(
                threadID: threadID,
                requestID: requestID,
                values: values,
                confirmed: confirmed
            )
        }
    }

    private var canSend: Bool {
        !isSending && !attachments.isUploading && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    private func load(keepingLiveReplies: Bool = false) async {
        let historyStart = historyStartSequence
        isLoading = messages.isEmpty
        if !delegated, roles.isEmpty, let loaded = try? await client.rolesList() {
            roles = loaded
            normalizeSelectedRole()
        }
        if !delegated, let threads = try? await client.pureThreads(),
           let thread = threads.first(where: { $0.threadID == threadID }) {
            threadTitle = thread.displayTitle
        }
        do {
            let page = try await client.pureThreadMessages(threadID: threadID, delegated: delegated)
            guard historyStart == historyStartSequence else { return }
            if let title = page.title, !title.isEmpty { threadTitle = title }
            messages = page.messages
            hasMore = page.hasMore
            if !keepingLiveReplies {
                liveStates.removeAll()
                liveOrder.removeAll()
            } else if delegated {
                let savedIDs = Set(page.messages.map(\.id))
                liveOrder.removeAll { savedIDs.contains($0) }
                for id in savedIDs { liveStates.removeValue(forKey: id) }
            }
            errorMessage = nil
        } catch {
            guard historyStart == historyStartSequence else { return }
            errorMessage = Self.message(for: error)
        }
        isLoading = false
    }

    @MainActor
    private func loadOlder() async {
        guard !isLoadingOlder, let firstSequence = messages.first?.sequence else { return }
        let historyStart = historyStartSequence
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            let page = try await client.pureThreadMessages(
                threadID: threadID,
                before: firstSequence,
                limit: 100,
                delegated: delegated
            )
            guard historyStart == historyStartSequence else { return }
            let existing = Set(messages.map(\.id))
            messages = page.messages.filter { !existing.contains($0.id) } + messages
            hasMore = page.hasMore
        } catch {
            guard historyStart == historyStartSequence else { return }
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend else { return }
        let attachmentIDs = attachments.idsForSend()
        let sentDraft = draft
        let historyStart = historyStartSequence
        isSending = true
        stopRequested = false
        errorMessage = nil
        defer {
            isSending = false
            stopRequested = false
        }
        do {
            let result = try await client.sendPureThreadMessage(
                threadID: threadID,
                text: text,
                roleID: selectedRoleID,
                attachmentIDs: attachmentIDs
            )
            guard historyStart == historyStartSequence else { return }
            if draft == sentDraft { draft = "" }
            attachments.removeSent(attachmentIDs)
            if let message = result.message, !messages.contains(where: { $0.id == message.id }) {
                messages.append(message)
            }
            if let reply = result.reply, !messages.contains(where: { $0.id == reply.id }) {
                messages.append(reply)
            }
        } catch {
            if !stopRequested && historyStart == historyStartSequence {
                errorMessage = Self.message(for: error)
            }
        }
    }

    @MainActor
    private func applyNewSession(_ historyStart: Int) {
        guard historyStart > historyStartSequence else { return }
        historyStartSequence = historyStart
        messages.removeAll()
        liveStates.removeAll()
        liveOrder.removeAll()
        hasMore = false
        isLoading = false
        isNearBottom = true
        errorMessage = nil
        draft = ""
        composerFocused = false
        attachments = ChatV1Attachments()
        selectingMessageText = nil
        openedSecretInput = nil
        pendingSecretInputs.removeAll()
        questionRequestID = UUID()
        questionSnapshot = nil
        submittedQuestionIDs.removeAll()
        contextRequestID = UUID()
        contextSnapshot = nil
        contextSheetRoleID = nil
    }

    @MainActor
    private func renameThread() async {
        guard !isMutating else { return }
        let title = renameTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            let updated = try await client.renamePureThread(threadID: threadID, title: title)
            threadTitle = updated.displayTitle
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func deleteThread() async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            try await client.deletePureThread(threadID: threadID)
            dismiss()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func stop() async {
        guard isSending || !liveReplies.isEmpty, !isStopping else { return }
        isStopping = true
        stopRequested = true
        defer { isStopping = false }
        do {
            _ = try await client.stopPureThread(threadID: threadID)
        } catch {
            errorMessage = Self.message(for: error)
        }
        liveStates.removeAll()
        liveOrder.removeAll()
        await load()
    }

    @MainActor
    private func refreshSecretInputs() async {
        let historyStart = historyStartSequence
        guard let requests = try? await client.pendingPureThreadSecrets(threadID: threadID),
              historyStart == historyStartSequence else { return }
        let now = Date()
        pendingSecretInputs = requests.filter { $0.expiryDate.map { $0 > now } ?? true }
        if let opened = openedSecretInput,
           !pendingSecretInputs.contains(where: { $0.id == opened.id }) {
            openedSecretInput = nil
        }
    }

    private func normalizeSelectedRole() {
        if let preferredRoleID, !preferredRoleID.isEmpty {
            selectedRoleID = preferredRoleID
            return
        }
        let accounts = roleAccounts.compactMap(\.accountID)
        guard !accounts.isEmpty else {
            selectedRoleID = "u-secretary"
            return
        }
        if accounts.contains(selectedRoleID) { return }
        if accounts.contains("u-secretary") {
            selectedRoleID = "u-secretary"
        } else if let first = accounts.first {
            selectedRoleID = first
        }
    }

    private func subscribe() {
        realtimeObserver.replace(add: {
            realtime.addObserver { event in
                if delegated {
                    switch event {
                    case .connected:
                        Task { @MainActor in await load(keepingLiveReplies: true) }
                    case let .roleChatMessage(chatID, _) where chatID == threadID:
                        Task { @MainActor in await load(keepingLiveReplies: true) }
                    case let .roleChatV1Event(chatID, _, update) where chatID == threadID:
                        Task { @MainActor in applyLiveEvent(update) }
                    default:
                        break
                    }
                    return
                }
                if case let .unknown("chat:thread_session_reset", raw) = event,
                   case let .object(fields) = raw,
                   fields["chat_id"]?.stringValue == threadID,
                   case let .number(sequence)? = fields["history_start_seq"],
                   let historyStart = Int(exactly: sequence) {
                    Task { @MainActor in applyNewSession(historyStart) }
                    return
                }
                if case .connected = event {
                    Task { @MainActor in await refreshQuestion() }
                    return
                }
                if case let .unknown(type, raw) = event,
                   case let .object(fields) = raw,
                   ChatV1ComposerPolicy.chromeSignal(
                       eventType: type, payloadChatID: fields["chat_id"]?.stringValue, chatID: threadID
                   ) == .reloadStatus {
                    Task { @MainActor in await refreshQuestion() }
                    return
                }
                if case let .chatSecretInputsChanged(chatID) = event, chatID == threadID {
                    Task { @MainActor in await refreshSecretInputs() }
                    return
                }
                guard case let .roleChatV1Event(chatID, _, update) = event,
                      chatID == threadID else { return }
                Task { @MainActor in
                    applyLiveEvent(update)
                }
            }
        }, remove: realtime.removeObserver)
    }

    @MainActor
    private func applyLiveEvent(_ event: MessageEventV1) {
        if delegated, messages.contains(where: { $0.id == event.messageID }) { return }
        var state = liveStates[event.messageID]
            ?? MessageStateV1(conversationID: threadID, messageID: event.messageID)
        _ = MessageReducerV1.reduce(&state, event: event)
        liveStates[event.messageID] = state
        if state.message != nil, !liveOrder.contains(event.messageID) {
            liveOrder.append(event.messageID)
        }
        if state.requiresSnapshot {
            Task { await load(keepingLiveReplies: delegated) }
            return
        }
        switch event.type {
        case .messageComplete, .messageError:
            Task {
                await load(keepingLiveReplies: delegated)
                if !delegated { await refreshContext() }
            }
        default:
            break
        }
    }

    private struct PureThreadLiveDraft: Identifiable {
        let id: String
        let blocks: [MessageBlockV1]
    }

    private static func message(for error: Error) -> String {
        if let localized = error as? LocalizedError, let text = localized.errorDescription, !text.isEmpty {
            return text
        }
        return error.localizedDescription
    }
}
