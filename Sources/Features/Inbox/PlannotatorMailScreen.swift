import SwiftUI

/// A letter in the existing Inbox, not an embedded web app.
struct PlannotatorMailScreen: View {
    let route: PlannotatorMailRoute
    let onSent: () async -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var mail: PlannotatorMail?
    @State private var draft = ""
    @State private var pendingReply: PlannotatorMailReply?
    @State private var loadError: String?
    @State private var sendError: String?
    @State private var loading = false
    @State private var sending = false
    @FocusState private var composing: Bool

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TFSpacing.md) {
                    if let mail {
                        Text(mail.title)
                            .tfText(.title).fontWeight(.semibold)
                            .accessibilityAddTraits(.isHeader)
                        if let project = mail.project, !project.isEmpty {
                            Text(project).tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                        if mail.messages.isEmpty {
                            Text("В переписке пока нет сообщений.").foregroundStyle(Color.tfSub)
                        }
                        ForEach(mail.messages) { message in
                            Divider()
                            letter(message)
                        }
                    } else if loading || loadError == nil {
                        TFLoading(.block).accessibilityLabel("Загружаем письмо")
                            .frame(maxWidth: .infinity)
                    }
                    if let loadError {
                        Text(loadError).foregroundStyle(Color.tfSub)
                        Button("Повторить") { Task { await load() } }
                    }
                    Color.clear.frame(height: 1).id("plannotator.mail.end")
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(TFSpacing.screenHorizontal)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await load() }
            .onChange(of: mail?.messages.last?.id) { old, _ in
                if old == nil || mail?.messages.last?.from_owner == true {
                    reader.scrollTo("plannotator.mail.end", anchor: .bottom)
                }
            }
        }
        .navigationTitle("Письмо")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let original = route.originalURL {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openURL(original) } label: {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .accessibilityLabel("Открыть в Plannotator")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let mail {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    Divider()
                    if let sendError {
                        Text(sendError).tfText(.meta).foregroundStyle(Color.tfSub)
                    } else if draft.utf16.count > 12_000 {
                        Text("До 12 000 символов в одном ответе.").tfText(.meta).foregroundStyle(Color.tfSub)
                    }
                    if mail.reply_to != nil || pendingReply != nil {
                        HStack(alignment: .bottom, spacing: TFSpacing.sm) {
                            TextField("Ответить", text: $draft, axis: .vertical)
                                .lineLimit(1...4)
                                .focused($composing)
                                .disabled(sending)
                                .padding(.vertical, TFSpacing.sm)
                            Button {
                                Task { await send() }
                            } label: {
                                Image(systemName: sending ? "ellipsis" : "arrow.up.circle.fill")
                                    .imageScale(.large)
                            }
                            .frame(minWidth: TFHitTarget.min, minHeight: TFHitTarget.min)
                            .disabled(sending || loading || !canSend)
                            .accessibilityLabel(sending ? "Отправляем ответ" : "Отправить ответ")
                        }
                    } else if route.originalURL != nil {
                        Text("Ответ на это письмо доступен в оригинальном Plannotator.")
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                    }
                }
                .padding(.horizontal, TFSpacing.screenHorizontal)
                .padding(.bottom, TFSpacing.sm)
                .background(.bar)
            }
        }
        .task {
            await load()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
                if scenePhase == .active, !composing, draft.isEmpty, mail != nil {
                    await load(quiet: true)
                }
            }
        }
    }

    private func letter(_ message: PlannotatorMailMessage) -> some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(message.author).tfText(.body).fontWeight(.semibold)
                Spacer()
                if let date = message.date {
                    Text(AttentionInboxPolicy.dateLine(createdAt: date, now: Date()))
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                }
            }
            if !message.body.isEmpty {
                // Markdown is rendered by SwiftUI only; no embedded HTML or remote views.
                Text((try? AttributedString(markdown: message.body,
                      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                     ?? AttributedString(message.body))
                    .tfText(.body)
                    .textSelection(.enabled)
            }
        }
    }

    private var canSend: Bool {
        let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !cleaned.isEmpty && cleaned.utf16.count <= 12_000 &&
            (mail?.reply_to != nil || pendingReply?.body == cleaned)
    }

    private func load(quiet: Bool = false) async {
        guard !loading, !sending else { return }
        loading = true
        loadError = nil
        defer { loading = false }
        do {
            mail = try await APIClient().request(.get, route.endpoint, caching: false)
        } catch is CancellationError {
            return
        } catch APIError.routeMissing {
            loadError = "На сервере ещё нет нативных писем. Откройте оригинал по кнопке в шапке."
        } catch {
            if !quiet { loadError = error.localizedDescription }
        }
    }

    private func send() async {
        guard !sending, !loading,
              let reply = PlannotatorMailReply.make(body: draft, target: mail?.reply_to, retry: pendingReply)
        else { return }
        pendingReply = reply
        sending = true
        sendError = nil
        defer { sending = false }
        do {
            let receipt: PlannotatorMailReceipt = try await APIClient().request(.post, route.endpoint, body: reply)
            if let mail, !mail.messages.contains(where: { $0.id == receipt.message.id }) {
                self.mail?.messages.append(receipt.message)
            }
            draft = ""
            pendingReply = nil
            composing = false
            await onSent()
        } catch {
            sendError = error.localizedDescription
        }
    }
}
