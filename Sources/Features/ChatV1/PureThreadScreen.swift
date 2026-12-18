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

    init(threadID: String, preferredRoleID: String? = nil) {
        self.threadID = threadID
        self.preferredRoleID = preferredRoleID
    }

    @Environment(RealtimeClient.self) private var realtime
    @Environment(\.dismiss) private var dismiss
    @State private var dictation = DictationEngine.shared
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
    @State private var pendingAttachments: [PureThreadPendingAttachment] = []
    @State private var photoItem: PhotosPickerItem?
    @State private var showingFileImporter = false
    @State private var isUploadingAttachment = false
    @State private var pendingSecretInputs: [PendingSecretInput] = []
    @State private var openedSecretInput: PendingSecretInput?

    private struct PureThreadPendingAttachment: Identifiable {
        let id: String
        let fileName: String
    }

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
                    } else if messages.isEmpty {
                        Text("Напишите сообщение — ответит выбранный агент.")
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
            ToolbarItem(placement: .topBarTrailing) {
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
        .tfSheet(item: $openedSecretInput) { request in
            ScrollView {
                SecretFormWidget(data: WidgetData(raw: [
                    "secret_request_id": request.id,
                    "title": request.title,
                    "purpose": request.purpose,
                    "fields": request.fields.map { ["id": $0.id, "label": $0.label] }
                ]))
                .id(request.id)
                .environment(\.tfSecretInputEndpoint, pureSecretEndpoint)
                .padding(TFSpacing.screenHorizontal)
            }
            .tfScreenBackground()
            .onDisappear {
                Task { await refreshSecretInputs() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await attachPhoto(item); photoItem = nil }
        }
        .fileImporter(isPresented: $showingFileImporter, allowedContentTypes: [.item]) { result in
            guard case .success(let url) = result else { return }
            Task { await attachFile(url) }
        }
        .task {
            await load()
            await refreshSecretInputs()
            subscribe()
        }
        .onDisappear {
            realtimeObserver.clear(remove: realtime.removeObserver)
        }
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
            replyBlocks(blocks, messageID: message.id)
        }
    }

    private func replyBlocks(_ blocks: [MessageBlockV1], messageID: String) -> some View {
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
                        ChatWidgetView(json: json, widgetKey: widget.widgetIndex.map { String($0) })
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
                replyBlocks(draft.blocks, messageID: draft.id)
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
            if let request = pendingSecretInputs.first {
                Button {
                    openedSecretInput = request
                } label: {
                    HStack(spacing: TFSpacing.xs) {
                        Image(systemName: "lock.shield")
                        Text("Ввести секрет: \(request.title)")
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(TFFont.action)
                    .foregroundStyle(Color.tfText)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("thread.secretInput")
            }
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
            if !isNearBottom {
                HStack {
                    Spacer()
                    ChatScrollToBottomButton(action: { scrollDownTick += 1 })
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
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
            if !pendingAttachments.isEmpty || isUploadingAttachment {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: TFSpacing.xs) {
                        ForEach(pendingAttachments) { item in
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip")
                                Text(item.fileName).lineLimit(1)
                                Button {
                                    pendingAttachments.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Убрать вложение")
                            }
                            .font(TFFont.action)
                            .foregroundStyle(Color.tfText)
                            .padding(.horizontal, TFSpacing.sm)
                            .padding(.vertical, 6)
                            .background(Color.tfCard2, in: Capsule())
                        }
                        if isUploadingAttachment {
                            TFLoading(.inline)
                        }
                    }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                }
            }
            HStack(alignment: .bottom, spacing: TFSpacing.xs) {
                Menu {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("Фото", systemImage: "photo")
                    }
                    Button {
                        showingFileImporter = true
                    } label: {
                        Label("Файл", systemImage: "doc")
                    }
                } label: {
                    if isUploadingAttachment {
                        TFLoading(.inline)
                    } else {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 24, weight: .regular))
                            .foregroundStyle(Color.tfSub)
                    }
                }
                .disabled(isUploadingAttachment || isSending)
                .accessibilityLabel("Прикрепить")
                .accessibilityIdentifier("thread.attach")

                Button {
                    Task { await toggleDictation() }
                } label: {
                    if dictation.recordingState == .transcribing {
                        TFLoading(.inline)
                    } else {
                        Image(systemName: dictation.recordingState == .recording ? "stop.circle.fill" : "mic.fill")
                            .font(.system(size: 21, weight: .regular))
                            .foregroundStyle(dictation.recordingState == .recording ? Color.tfOrange : Color.tfSub)
                    }
                }
                .disabled(isSending || dictation.recordingState == .transcribing)
                .accessibilityLabel(dictation.recordingState == .recording ? "Закончить диктовку" : "Диктовать")
                .accessibilityIdentifier("thread.dictate")

                if !roleAccounts.isEmpty {
                    Menu {
                        ForEach(roleAccounts, id: \.accountID) { role in
                            Button {
                                if let account = role.accountID { selectedRoleID = account }
                            } label: {
                                if role.accountID == selectedRoleID {
                                    Label(role.title, systemImage: "checkmark")
                                } else {
                                    Text(role.title)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 22, weight: .regular))
                            .foregroundStyle(Color.tfSub)
                            .padding(.vertical, TFSpacing.xs)
                    }
                    .accessibilityLabel("Агент: \(selectedRoleTitle)")
                    .accessibilityIdentifier("thread.agentPicker")
                }

                TextField("Сообщение", text: $draft, axis: .vertical)
                    .font(TFFont.input)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(1...5)
                    .padding(.horizontal, TFSpacing.sm)
                    .padding(.vertical, TFSpacing.xs)
                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                    .accessibilityIdentifier("thread.composer")

                if isSending || !liveReplies.isEmpty {
                    Button {
                        Task { await stop() }
                    } label: {
                        if isStopping {
                            TFLoading(.inline)
                        } else {
                            Image(systemName: "stop.circle.fill")
                                .font(.system(size: 28, weight: .regular))
                                .foregroundStyle(Color.tfText)
                        }
                    }
                    .disabled(isStopping)
                    .accessibilityLabel("Остановить")
                    .accessibilityIdentifier("thread.stop")
                } else {
                    Button {
                        Task { await send() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 28, weight: .regular))
                            .foregroundStyle(canSend ? Color.tfText : Color.tfDim)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("Отправить")
                    .accessibilityIdentifier("thread.send")
                }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.vertical, TFSpacing.xs)
        }
        .padding(.bottom, TFSpacing.xs)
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
        !isSending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @MainActor
    private func load() async {
        isLoading = messages.isEmpty
        if roles.isEmpty, let loaded = try? await client.rolesList() {
            roles = loaded
            normalizeSelectedRole()
        }
        if let threads = try? await client.pureThreads(),
           let thread = threads.first(where: { $0.threadID == threadID }) {
            threadTitle = thread.displayTitle
        }
        do {
            let page = try await client.pureThreadMessages(threadID: threadID)
            messages = page.messages
            hasMore = page.hasMore
            liveStates.removeAll()
            liveOrder.removeAll()
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
        isLoading = false
    }

    @MainActor
    private func loadOlder() async {
        guard !isLoadingOlder, let firstSequence = messages.first?.sequence else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            let page = try await client.pureThreadMessages(
                threadID: threadID,
                before: firstSequence,
                limit: 100
            )
            let existing = Set(messages.map(\.id))
            messages = page.messages.filter { !existing.contains($0.id) } + messages
            hasMore = page.hasMore
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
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
                attachmentIDs: pendingAttachments.map(\.id)
            )
            draft = ""
            pendingAttachments.removeAll()
            if let message = result.message, !messages.contains(where: { $0.id == message.id }) {
                messages.append(message)
            }
            if let reply = result.reply, !messages.contains(where: { $0.id == reply.id }) {
                messages.append(reply)
            }
        } catch {
            if !stopRequested {
                errorMessage = Self.message(for: error)
            }
        }
    }

    @MainActor
    private func attachPhoto(_ item: PhotosPickerItem) async {
        guard !isUploadingAttachment else { return }
        isUploadingAttachment = true
        defer { isUploadingAttachment = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let uploaded = try await client.uploadPureThreadAttachment(
                fileName: "photo-\(UUID().uuidString.prefix(8)).\(ext)",
                data: data,
                mime: mime
            )
            pendingAttachments.append(PureThreadPendingAttachment(id: uploaded.id, fileName: uploaded.fileName))
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    @MainActor
    private func attachFile(_ url: URL) async {
        guard !isUploadingAttachment else { return }
        isUploadingAttachment = true
        defer { isUploadingAttachment = false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let ext = url.pathExtension.lowercased()
            let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
            let uploaded = try await client.uploadPureThreadAttachment(
                fileName: url.lastPathComponent,
                data: data,
                mime: mime
            )
            pendingAttachments.append(PureThreadPendingAttachment(id: uploaded.id, fileName: uploaded.fileName))
        } catch {
            errorMessage = Self.message(for: error)
        }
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
    private func toggleDictation() async {
        switch dictation.recordingState {
        case .idle, .failed:
            await dictation.startRecording()
        case .recording:
            guard let transcript = await dictation.stopRecordingAndTranscribe() else { return }
            let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                draft = text
            } else {
                draft += " " + text
            }
        case .transcribing:
            break
        }
    }

    @MainActor
    private func refreshSecretInputs() async {
        guard let requests = try? await client.pendingPureThreadSecrets(threadID: threadID) else { return }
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
        var state = liveStates[event.messageID]
            ?? MessageStateV1(conversationID: threadID, messageID: event.messageID)
        _ = MessageReducerV1.reduce(&state, event: event)
        liveStates[event.messageID] = state
        if state.message != nil, !liveOrder.contains(event.messageID) {
            liveOrder.append(event.messageID)
        }
        if state.requiresSnapshot {
            Task { await load() }
            return
        }
        switch event.type {
        case .messageComplete, .messageError:
            Task { await load() }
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
