import SwiftUI

/// Диагностика конкретного треда. Никаких запросов к модели и записей в ленту.
struct ChatV1EssenceSheet: View {
    let chatID: String
    @State private var panel: ChatEssencePanel?
    @State private var loading = false
    @State private var errorText: String?
    private let api = APIClient()

    var body: some View {
        NavigationStack {
            List {
                if loading && panel == nil { TFLoading(.inline) }
                if let errorText {
                    TFErrorBanner(errorText, variant: .inline)
                    Button("Повторить") { Task { await load() } }
                } else if let panel {
                    if panel.roles.isEmpty {
                        Text("В этом чате пока нет журнала ролей.")
                            .foregroundStyle(Color.tfSub)
                    }
                    ForEach(panel.roles) { role in roleSection(role) }
                }
            }
            .navigationTitle("Журнал смыслов")
            .navigationBarTitleDisplayMode(.inline)
            .task { await load() }
            .task(id: isWorking) {
                // Обновление только при активной попытке и открытой шторке.
                guard isWorking else { return }
                while !Task.isCancelled, isWorking {
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    await load()
                }
            }
            .refreshable { await load() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private var isWorking: Bool { panel?.roles.contains(where: { $0.status == "working" }) == true }

    @ViewBuilder private func roleSection(_ role: ChatEssenceRoleStatus) -> some View {
        Section(role.name) {
            LabeledContent("Статус") {
                Text(role.statusTitle)
                    .foregroundStyle(role.status == "error" ? Color.tfRed : role.status == "working" ? Color.tfGreen : Color.tfSub)
            }
            if role.status == "waiting" || role.status == "unknown" {
                Text(role.waitingTitle).font(TFFont.caption).foregroundStyle(Color.tfSub)
            }
            if let error = role.errorTitle {
                LabeledContent("Последняя ошибка", value: error)
            }
            LabeledContent("Модель") { Text(role.model).multilineTextAlignment(.trailing) }
            if let model = role.lastAttemptModel, model != role.model {
                LabeledContent("Модель последней попытки", value: model)
            }
            LabeledContent("Последняя попытка", value: dateText(role.lastAttemptAt))
            LabeledContent("Последняя запись", value: dateText(role.lastSuccessAt))
            LabeledContent("Новые сообщения", value: "\(role.pendingMessages) / \(role.minMessages)")
            LabeledContent("Пауза между сборами", value: role.cooldownMinutes.formatted() + " мин")
            LabeledContent("Записей в журнале", value: role.entries.formatted())
            LabeledContent("Выгружено в AgentMemory", value: role.synced.formatted())
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("Тезисы для следующего хода")
                    .font(TFFont.body)
                Text("Точный блок журнала для текущей сборки контекста, не снимок прошлого запроса.")
                    .font(TFFont.caption)
                    .foregroundStyle(Color.tfSub)
                if role.prompt.isEmpty {
                    Text("Блок пока пуст").foregroundStyle(Color.tfSub)
                } else {
                    Text(role.prompt)
                        .font(TFFont.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityIdentifier("chat.essence.prompt." + role.role)
        }
    }

    private func dateText(_ value: String?) -> String {
        guard let value else { return "Ещё не было" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let withMilliseconds = formatter.date(from: value)
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = withMilliseconds ?? formatter.date(from: value) else { return value }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    @MainActor private func load() async {
        guard !loading, !Task.isCancelled else { return }
        loading = true
        defer { loading = false }
        do {
            let result = try await api.chatEssence(chatId: chatID)
            guard !Task.isCancelled else { return }
            panel = result
            errorText = nil
        } catch {
            guard !Task.isCancelled else { return }
            panel = nil
            errorText = error.localizedDescription
        }
    }
}
