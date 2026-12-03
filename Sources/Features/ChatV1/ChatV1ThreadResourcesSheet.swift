import SwiftUI

/// Шторка «Ресурсы треда» в Chat V1: контекст и пороги сжатия, субагенты,
/// коллеги по фактическим обращениям, вложения и артефакты.
///
/// Данные — только с сервера (`GET /api/chats/:id/thread-resources`). Пороги
/// показываются подтверждёнными или словами «не измерены»: выдуманных
/// процентов здесь нет (Task 1 плана композера).
struct ChatV1ThreadResourcesSheet: View {
    let chatID: String

    @Environment(\.dismiss) private var dismiss
    @State private var resources: ChatThreadResources?
    @State private var errorText: String?
    @State private var loading = false

    private let api = APIClient()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    if loading && resources == nil {
                        TFLoading(.block)
                            .frame(maxWidth: .infinity)
                            .padding(.top, TFSpacing.xl)
                    } else if let resources {
                        contextCard(resources.context)
                        listCard("Субагенты", empty: "Нет веток и фоновых поручений") {
                            ForEach(resources.subagents) { item in
                                TFListRow(
                                    icon: item.kind == "branch" ? "arrow.triangle.branch" : "person.2",
                                    iconStyle: .plain,
                                    title: item.title ?? "Без названия",
                                    subtitle: item.kind == "branch" ? "ветка" : "фоновое поручение"
                                )
                            }
                        }
                        listCard("Коллеги", empty: "Обращений в этом треде не было") {
                            ForEach(resources.colleagues) { item in
                                TFListRow(
                                    icon: item.direction == "incoming" ? "arrow.down.left" : "arrow.up.right",
                                    iconStyle: .plain,
                                    title: item.title ?? item.roleID,
                                    subtitle: "\(item.direction == "incoming" ? "к нам" : "от нас") · \(item.count)"
                                )
                            }
                        }
                        listCard("Вложения", empty: "Вложений нет") {
                            ForEach(resources.attachments) { item in
                                TFListRow(icon: "paperclip", iconStyle: .plain, title: item.name, subtitle: item.mime)
                            }
                        }
                        listCard("Артефакты", empty: "Артефактов нет") {
                            ForEach(resources.artifacts) { item in
                                TFListRow(icon: "doc.text", iconStyle: .plain, title: item.title ?? item.path, subtitle: item.kind)
                            }
                        }
                    }
                    if let errorText {
                        Text(errorText)
                            .tfText(.action)
                            .foregroundStyle(Color.tfRed)
                            .padding(.horizontal, TFSpacing.lg)
                    }
                }
                .padding(.vertical, TFSpacing.md)
            }
            .tfScreenBackground()
            .navigationTitle("Ресурсы треда")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func contextCard(_ context: ChatThreadResources.Context) -> some View {
        TFCard {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("Контекст").tfText(.title)
                if let tokens = context.tokens, let window = context.contextWindow {
                    Text("Занято \(tokens) из \(window) токенов")
                        .tfText(.body)
                } else {
                    Text("Замера нет: в этом чате ещё не было хода роли")
                        .tfText(.body)
                        .foregroundStyle(Color.tfSub)
                }
                if context.compaction.isConfirmed,
                   let high = context.compaction.highTokens,
                   let low = context.compaction.lowTokens {
                    Text("Сжатие: порог \(high), цель \(low)")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                } else {
                    Text("Пороги сжатия не измерены — сервер их не подтвердил")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                }
                if !context.compaction.fits, let reason = context.compaction.reason {
                    Text(reason)
                        .tfText(.action)
                        .foregroundStyle(Color.tfRed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    @ViewBuilder
    private func listCard<Content: View>(
        _ title: String,
        empty: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        TFCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
                    .padding(.horizontal, TFSpacing.lg)
                    .padding(.top, TFSpacing.sm)
                content()
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            resources = try await api.chatThreadResources(chatID: chatID)
            errorText = nil
        } catch {
            errorText = "Ресурсы треда: \(error.localizedDescription)"
        }
    }
}
