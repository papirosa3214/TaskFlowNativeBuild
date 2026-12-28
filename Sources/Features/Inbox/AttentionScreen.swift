import SwiftUI
import UIKit
import Observation

/// Текст правил для шторки по кнопке «i» во «Входящих».
private struct InboxInfoSheet: Identifiable {
    let id = UUID()
    let text: String
}

/// Only actionable owner requests. Opening a ticket never approves its action.
///
/// Данные и «что новое» держит общий `AttentionInboxStore` в корне приложения:
/// один запрос на всё приложение и одно число для красного кружка на вкладке
/// (владелец 15.11.2026).
struct AttentionScreen: View {
    @Environment(AttentionInboxStore.self) private var inbox
    @Environment(\.openURL) private var openURL
    @State private var plannotatorOpenError = false
    @State private var answeringTicket: ApiAttentionTicket?
    @State private var answeringT3: T3PendingApproval?
    @Environment(\.openRoute) private var openRoute
    @Environment(SessionStore.self) private var session
    @State private var infoSheet: InboxInfoSheet?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if let error = inbox.errorMessage {
                    TFErrorBanner(error, variant: .block)
                    Button("Повторить") { Task { await inbox.load() } }
                }
                if inbox.data != nil {
                    let tickets = inbox.tickets
                    if tickets.isEmpty && inbox.t3Approvals.isEmpty && inbox.errorMessage == nil && inbox.t3Error == nil && inbox.t3UnavailableHosts.isEmpty {
                        TFEmptyState(
                            icon: "tray",
                            text: "Нет обращений",
                            description: "Агенты не ждут вашего ответа или решения."
                        )
                    }
                    ForEach(AttentionTicketSection.grouping(tickets)) { section in
                        Section {
                            ForEach(section.tickets) { ticket in
                                ticketLink(ticket)
                                    .padding(.vertical, TFSpacing.sm)
                                if ticket.id != section.tickets.last?.id {
                                    Divider()
                                }
                            }
                        } header: {
                            TFSectionHeader(section.title, style: .inbox, leading: AnyView(
                                Image(systemName: section.symbol)
                                    .imageScale(.large)
                                    .foregroundStyle(ticketAccent(section.tickets[0]))
                                    .accessibilityHidden(true)
                            ))
                        }
                    }
                } else if inbox.isLoading {
                    TFLoading(.block)
                }
                if session.currentUser?.role == .owner {
                    TFErrorBanner(inbox.t3Error)
                    if !inbox.t3UnavailableHosts.isEmpty {
                        TFErrorBanner("Не удалось проверить разрешения T3 на некоторых машинах.")
                    }
                    if !inbox.t3Approvals.isEmpty {
                        Section {
                            ForEach(inbox.t3Approvals) { approval in
                                Button {
                                    inbox.markT3Seen(approval)
                                    answeringT3 = approval
                                } label: { t3TicketCard(approval) }
                                    .buttonStyle(TFTapRowStyle())
                                    .padding(.vertical, TFSpacing.sm)
                                if approval.id != inbox.t3Approvals.last?.id { Divider() }
                            }
                        } header: {
                            TFSectionHeader("Разрешения T3 Code", style: .inbox, leading: AnyView(
                                Image(systemName: "checkmark.shield").imageScale(.large)
                                    .foregroundStyle(Color.tfTeal).accessibilityHidden(true)))
                        }
                    }
                }
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.vertical, TFSpacing.md)
        }
        .tfNativeHeader("Входящие", displayMode: .large, caps: true)
        .tfScreenBackground()
        .tint(Color.tfText)
        .hintAnchor(HintAnchorID.inboxTickets)
        .refreshable {
            await inbox.load()
            if session.currentUser?.role == .owner { await inbox.loadT3Approvals() }
        }
        .onAppear {
            Task { await inbox.load() }
            if session.currentUser?.role == .owner { Task { await inbox.loadT3Approvals() } }
        }
        // Ушёл со «Входящих» — всё показанное прочитано, красное число гаснет.
        .onDisappear { inbox.markAllSeen() }
        .toolbar {
            if session.currentUser?.role == .owner {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openPlannotator(inbox.data?.plannotatorURL) } label: {
                        Image(systemName: "arrow.up.right.square")
                    }
                    .accessibilityLabel("Открыть в Plannotator")
                }
            }
        }
        .alert("Не удалось открыть Plannotator", isPresented: $plannotatorOpenError) {
            Button("Обновить входящие") { Task { await inbox.load() } }
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Проверьте подключение и доступность Plannotator.")
        }
        .tfSheet(item: $answeringTicket, onDismiss: { Task { await inbox.load() } }) { ticket in
            if let question = ticket.question {
                NavigationStack {
                    ScrollView {
                        if let info = question.info, !info.isEmpty {
                            Button {
                                infoSheet = InboxInfoSheet(text: info)
                            } label: {
                                Label("Правила ответа", systemImage: "info.circle")
                            }
                            .buttonStyle(.plain)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfSub)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, TFSpacing.screenHorizontal)
                            .padding(.top, TFSpacing.sm)
                        }
                        RoleQuestionCard(question: question, nativePresentation: true) { answers, note in
                            if let chatID = ticket.chat_id, !chatID.isEmpty {
                                _ = try await APIClient().answerChatQuestion(
                                    chatID: chatID, questionID: question.id, answers: answers, note: note
                                )
                            } else {
                                // Вопрос без чата — ответ по номеру вопроса.
                                try await APIClient().answerQuestion(questionID: question.id, answers: answers, note: note)
                            }
                            answeringTicket = nil
                            await inbox.load()
                        }
                        .padding(TFSpacing.screenHorizontal)
                    }
                    .navigationTitle("Ответ агенту")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Закрыть") { answeringTicket = nil }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.hidden)
            }
        }
        .tfSheet(item: $answeringT3, onDismiss: { Task { await inbox.loadT3Approvals() } }) { approval in
            NavigationStack {
                ScrollView {
                    T3ExternalApprovalCard(approval: approval,
                                           canRespond: inbox.t3Sending == nil && inbox.t3Approvals.contains(approval),
                                           maxHeight: 320) { decision in
                        try await inbox.respondT3(approval, decision: decision)
                        answeringT3 = nil
                    }
                    TFButton("Открыть тред", variant: .secondary) {
                        answeringT3 = nil
                        openRoute?(.t3Thread(hostID: approval.hostId, threadID: approval.threadId))
                    }
                }
                .padding(TFSpacing.screenHorizontal)
                .navigationTitle("Разрешение T3 Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { answeringT3 = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
        .tfSheet(item: $infoSheet) { item in
            NavigationStack {
                ScrollView {
                    Text(item.text)
                        .tfChatText(.body)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(TFSpacing.screenHorizontal)
                        .padding(.vertical, TFSpacing.md)
                }
                .navigationTitle("Правила ответа")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { infoSheet = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.hidden)
        }
    }

    @ViewBuilder
    private func ticketLink(_ ticket: ApiAttentionTicket) -> some View {
        switch ticket.action {
        case .answer:
            HStack(alignment: .center, spacing: TFSpacing.xs) {
                Button {
                    inbox.markSeen(ticket.id)
                    answeringTicket = ticket
                } label: { ticketCard(ticket) }
                    .buttonStyle(TFTapRowStyle())
                if let info = ticket.question?.info, !info.isEmpty {
                    Button {
                        inbox.markSeen(ticket.id)
                        infoSheet = InboxInfoSheet(text: info)
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Color.tfDim)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Правила ответа")
                    .accessibilityIdentifier("inbox.info." + ticket.id)
                }
            }
        case .task(let id):
            TaskCardLink(taskID: id) { ticketCard(ticket) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { inbox.markSeen(ticket.id) })
        case .chat(_):
            NavigationLink(value: AppRoute.chat) { ticketCard(ticket) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { inbox.markSeen(ticket.id) })
        case .plannotator(let route):
            Button {
                openPlannotator(route.originalURL, seenKey: ticket.seenKey)
            } label: { ticketCard(ticket) }
                .buttonStyle(TFTapRowStyle())
        case .link(let url):
            Button {
                inbox.markSeen(ticket.id)
                UIApplication.shared.open(url)
            } label: { ticketCard(ticket) }
                .buttonStyle(TFTapRowStyle())
        case nil:
            ticketCard(ticket)
        }
    }

    /// Native Inbox retains the list and unread state; Plannotator owns its UI.
    private func openPlannotator(_ url: URL?, seenKey: String? = nil) {
        guard let url else {
            plannotatorOpenError = true
            return
        }
        openURL(url) { accepted in
            if accepted {
                if let seenKey { inbox.markSeen(seenKey) }
            } else {
                plannotatorOpenError = true
            }
        }
    }

    /// Строка как письмо: кто пишет и когда — сверху, суть — ниже. Новое
    /// (ещё не нажатое) отличается точкой, жирным текстом и цветом роли.
    private func ticketCard(_ ticket: ApiAttentionTicket) -> some View {
        let isNew = AttentionInboxPolicy.isNew(ticket.seenKey, seen: inbox.seen)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                Circle()
                    .fill(ticketAccent(ticket))
                    .frame(width: 7, height: 7)
                    .opacity(isNew ? 1 : 0)
                    .accessibilityHidden(true)
                Text(ticket.role ?? "Команда")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfDim)
                    .lineLimit(1)
                Spacer(minLength: TFSpacing.sm)
                if let created = ticket.createdDate {
                    Text(AttentionInboxPolicy.dateLine(createdAt: created, now: Date()))
                        .tfText(.meta)
                        .foregroundStyle(Color.tfDim)
                        .lineLimit(1)
                }
            }
            if let summary = ticket.cardSummary {
                Text(summary)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .fontWeight(isNew ? .semibold : .regular)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .firstTextBaseline, spacing: TFSpacing.xs) {
                Text(ticket.cardTitle)
                if let project = ticket.project, !project.isEmpty {
                    Text("·")
                    Text(project).lineLimit(1)
                }
            }
            .tfText(.meta)
            .foregroundStyle(Color.tfDim)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inbox.ticket." + ticket.id)
    }

    private func t3TicketCard(_ approval: T3PendingApproval) -> some View {
        let isNew = !inbox.seen.contains("t3:" + approval.id.string)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: TFSpacing.sm) {
                Circle().fill(Color.tfTeal).frame(width: 7, height: 7)
                    .opacity(isNew ? 1 : 0).accessibilityHidden(true)
                Text(approval.hostLabel ?? approval.hostId)
                    .tfText(.meta).foregroundStyle(Color.tfDim).lineLimit(1)
                Spacer(minLength: TFSpacing.sm)
                if let created = try? Date(approval.request.createdAt, strategy: .iso8601) {
                    Text(AttentionInboxPolicy.dateLine(createdAt: created, now: Date()))
                        .tfText(.meta).foregroundStyle(Color.tfDim).lineLimit(1)
                }
            }
            Text(approval.matchingItem?.reason ?? approval.matchingItem?.title ?? "Требуется разрешение")
                .tfText(.body).foregroundStyle(Color.tfText)
                .fontWeight(isNew ? .semibold : .regular).lineLimit(3)
            Text(approval.threadTitle ?? "T3 Code")
                .tfText(.meta).foregroundStyle(Color.tfDim).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("inbox.t3." + approval.id.string)
    }

    private func ticketAccent(_ ticket: ApiAttentionTicket) -> Color {
        switch ticket.kind {
        case "question": .tfPurple
        case "approval": .tfTeal
        case "decision": .tfOrange
        // Тревога TaskFlow — красный (поломка самого сервиса), блокировка — оранжевый.
        case "alert": .tfRed
        case "blocked": .tfOrange
        // Тред планготатора: не задача TaskFlow, а внешний разговор — синий.
        case "thread": .tfBlue
        default: .tfSub
        }
    }
}
