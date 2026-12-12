import SwiftUI
import UIKit
import Observation

/// Only actionable owner requests. Opening a ticket never approves its action.
///
/// Данные и «что новое» держит общий `AttentionInboxStore` в корне приложения:
/// один запрос на всё приложение и одно число для красного кружка на вкладке
/// (владелец 15.11.2026).
struct AttentionScreen: View {
    @Environment(AttentionInboxStore.self) private var inbox
    @State private var openedMail: PlannotatorMailRoute?
    @State private var answeringTicket: ApiAttentionTicket?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                if let error = inbox.errorMessage {
                    TFErrorBanner(error, variant: .block)
                    Button("Повторить") { Task { await inbox.load() } }
                }
                if inbox.data != nil {
                    let tickets = inbox.tickets
                    if tickets.isEmpty && inbox.errorMessage == nil {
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
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.vertical, TFSpacing.md)
        }
        .tfNativeHeader("Входящие", displayMode: .large, caps: true)
        .tfScreenBackground()
        .tint(Color.tfText)
        .hintAnchor(HintAnchorID.inboxTickets)
        .refreshable { await inbox.load() }
        .onAppear { Task { await inbox.load() } }
        // Ушёл со «Входящих» — всё показанное прочитано, красное число гаснет.
        .onDisappear { inbox.markAllSeen() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { break }
                if scenePhase == .active { await inbox.load() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await inbox.load() } }
        }
        .navigationDestination(item: $openedMail) { route in
            PlannotatorMailScreen(route: route) { await inbox.load() }
        }
        .tfSheet(item: $answeringTicket, onDismiss: { Task { await inbox.load() } }) { ticket in
            if let question = ticket.question {
                NavigationStack {
                    ScrollView {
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
    }

    @ViewBuilder
    private func ticketLink(_ ticket: ApiAttentionTicket) -> some View {
        switch ticket.action {
        case .answer:
            Button {
                inbox.markSeen(ticket.id)
                answeringTicket = ticket
            } label: { ticketCard(ticket) }
                .buttonStyle(TFTapRowStyle())
        case .task(let id):
            TaskCardLink(taskID: id) { ticketCard(ticket) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { inbox.markSeen(ticket.id) })
        case .chat(let id):
            NavigationLink(value: AppRoute.roleChat(id: id)) { ticketCard(ticket) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { inbox.markSeen(ticket.id) })
        case .plannotator(let route):
            Button {
                inbox.markSeen(ticket.seenKey)
                openedMail = route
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
