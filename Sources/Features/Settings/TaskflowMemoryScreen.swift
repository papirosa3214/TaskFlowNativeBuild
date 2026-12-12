import SwiftUI

/// Память TaskFlow и обращения агентов; подключение к AgentMemory —
/// по поручению владельца 28.11.2026.
///
/// Сверху — кто обращался и сколько записей держит. Ниже — поиск по банкам:
/// одно поле, живой запрос, найденное целиком (это память, а не превью).
struct TaskflowMemoryScreen: View {
    @Environment(SessionStore.self) private var session
    @State private var agents: [MemoryAgentStat] = []
    @State private var banks: [String] = []
    @State private var results: [MemoryBrowseItem] = []
    @State private var essence = MemoryEssenceViewModel(
        fetch: { try await APIClient().memoryEssence() },
        send: { try await APIClient().exportEssence(chatId: $0) }
    )
    @State private var query = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    private let api = APIClient()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TFSpacing.md) {
                TFErrorBanner(errorMessage, variant: .inline)

                if session.currentUser?.role == .owner {
                    NavigationLink(value: AppRoute.memoryObserverSettings) {
                        TFListRow(icon: "book.closed", iconStyle: .plain, title: "Наблюдатель памяти",
                                  subtitle: "Сохраняет отдельные факты и уроки", titleStyle: .body, chevron: .shown)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings-memory-observer")
                    TFDivider(inset: TFSpacing.screenHorizontal)
                }

                TFSectionHeader("Кто обращается")
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                if agents.isEmpty && isLoading {
                    TFLoading()
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                } else {
                    ForEach(agents) { agent in
                        TFListRow(
                            icon: "person.crop.circle",
                            iconStyle: .plain,
                            title: agent.name,
                            subtitle: agent.subtitle,
                            trailing: AnyView(
                                Text(agent.callsText)
                                    .font(TFFont.caption)
                                    .foregroundStyle(Color.tfSub)
                            ),
                            verticalPadding: TFSpacing.xs
                        )
                        .accessibilityIdentifier("memory.agent.\(agent.id)")
                        TFDivider(inset: TFSpacing.screenHorizontal)
                    }
                }

                TFSectionHeader("Журнал смыслов")
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .padding(.top, TFSpacing.sm)
                Text("Тезисы и причины решений, которые переживают сжатие контекста. Сырые сообщения здесь не хранятся — за точной формулировкой идёт поиск по чату.")
                    .font(TFFont.caption)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.screenHorizontal)

                if session.currentUser?.role == .owner {
                    NavigationLink {
                        ServerSettingsScreen(scope: .essence)
                    } label: {
                        TFListRow(icon: "slider.horizontal.3", iconStyle: .plain, title: "Параметры журнала смыслов",
                                  subtitle: "Когда собирать и сохранять тезисы", titleStyle: .body, chevron: .shown)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("memory.essence.settings")
                }

                TFErrorBanner(essence.errorMessage, variant: .inline)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                if essence.chats.isEmpty && essence.isLoading {
                    TFLoading()
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                } else if essence.chats.isEmpty && essence.hasLoaded {
                    TFEmptyState(icon: "text.book.closed", text: "Журнал пока пуст: тезисы появятся после нескольких ходов в чате")
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                } else {
                    ForEach(essence.chats) { chat in
                        TFCard(padding: TFSpacing.md) {
                            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(chat.title)
                                        .font(TFFont.body)
                                        .foregroundStyle(Color.tfText)
                                    Spacer()
                                    if chat.unsynced > 0 {
                                        Button(essence.exportingChatId == chat.chatId ? "Выгружаю…" : "В память") {
                                            Task { await essence.export(chatId: chat.chatId) }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .disabled(essence.exportingChatId != nil)
                                    }
                                }
                                Text(chat.subtitle)
                                    .font(TFFont.caption)
                                    .foregroundStyle(Color.tfSub)
                                if let preview = chat.last.first?.preview, !preview.isEmpty {
                                    Text(preview)
                                        .font(TFFont.caption)
                                        .foregroundStyle(Color.tfSub)
                                        .lineLimit(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .accessibilityIdentifier("memory.essence.\(chat.chatId)")
                    }
                }

                TFSectionHeader("Что лежит")
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .padding(.top, TFSpacing.sm)
                Text(banksLine)
                    .font(TFFont.caption)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .accessibilityIdentifier("memory.banks")

                if !query.isEmpty && results.isEmpty && !isLoading {
                    TFEmptyState(icon: "magnifyingglass", text: "По этому запросу в памяти ничего нет")
                        .padding(.horizontal, TFSpacing.screenHorizontal)
                        .padding(.top, TFSpacing.md)
                }

                ForEach(results) { item in
                    TFCard(padding: TFSpacing.md) {
                        VStack(alignment: .leading, spacing: TFSpacing.xs) {
                            Text(item.bankTitle)
                                .font(TFFont.caption)
                                .foregroundStyle(Color.tfSub)
                            Text(item.text)
                                .font(TFFont.body)
                                .foregroundStyle(Color.tfText)
                                .fixedSize(horizontal: false, vertical: true)
                            if let at = item.at {
                                Text(ChatListTime.label(at) ?? at)
                                    .font(TFFont.caption)
                                    .foregroundStyle(Color.tfSub)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .accessibilityIdentifier("memory.item.\(item.id)")
                }
            }
            .padding(.vertical, TFSpacing.md)
        }
        .tfScreenBackground()
        .tfNativeHeader("Память TaskFlow")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Что там лежит?")
        .task {
            async let agents: Void = loadAgents()
            async let journal: Void = essence.load()
            _ = await (agents, journal)
        }
        // Живой поиск: пауза в наборе — запрос. Ответ применяется только для
        // последнего введённого текста, иначе выдача «прыгает» назад.
        .task(id: query) {
            let text = query.trimmingCharacters(in: .whitespaces)
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await loadItems(text)
        }
    }

    private var banksLine: String {
        guard !banks.isEmpty else { return "" }
        return "Банков: \(banks.count) · \(banks.prefix(3).joined(separator: ", "))" +
            (banks.count > 3 ? " и ещё \(banks.count - 3)" : "")
    }

    private func loadAgents() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let envelope = try await api.memoryAgents()
            agents = envelope.agents
            banks = envelope.banks
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadItems(_ text: String) async {
        do {
            let envelope = try await api.memoryBrowse(query: text)
            guard !Task.isCancelled else { return }
            results = envelope.items
            banks = envelope.banks
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}
