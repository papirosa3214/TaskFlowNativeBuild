import SwiftUI

/// Замер контекста и операции сессии для композера Chat V1
/// (`docs/superpowers/plans/2026-12-03-chatv1-composer-menu.md`, Task 3).
///
/// Данные — только серверные: `GET /api/chats/:id/thread-resources`. Клиент
/// не досчитывает токены и не выдумывает границы сжатия: «не измерено» так и
/// остаётся словами, а не нулём или 85%.
@MainActor
@Observable
final class ChatV1ThreadContextStore {
    private(set) var resources: ChatThreadResources?
    private(set) var isLoading = false
    private(set) var errorText: String?
    /// Какая операция идёт сейчас: повторное нажатие не запускает вторую.
    private(set) var busyOperation: String?

    private let api = APIClient()

    func load(chatID: String) async {
        isLoading = true
        defer { isLoading = false }
        do {
            resources = try await api.chatThreadResources(chatID: chatID)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Сжатие — существующая серверная операция сессии; после неё пороги
    /// перечитываются, потому что замер меняется на сервере.
    func compact(chatID: String, roleID: String) async {
        guard busyOperation == nil else { return }
        busyOperation = "compact"
        defer { busyOperation = nil }
        do {
            try await api.compactRoleChatSession(chatID: chatID, roleID: roleID)
            await load(chatID: chatID)
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Новая сессия треда — отдельное серверное действие, не «новый тред».
    func startNewSession(chatID: String, roleID: String) async {
        guard busyOperation == nil else { return }
        busyOperation = "session"
        defer { busyOperation = nil }
        do {
            _ = try await api.newRoleChatSession(chatID: chatID, roleID: roleID)
            await load(chatID: chatID)
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Шторка контекста из удержания «+»: занятое окно, шкала, подтверждённые
/// сервером границы сжатия, состав и две операции сессии.
struct ChatV1ContextSheet: View {
    let chatID: String
    let roleID: String
    let snapshot: ChatContextSnapshot?
    let store: ChatV1ThreadContextStore

    @Environment(\.dismiss) private var dismiss

    private var context: ChatThreadResources.Context? { store.resources?.context }
    private var tokens: Int? { context?.tokens ?? snapshot?.tokens }
    private var window: Int? { context?.contextWindow ?? snapshot?.contextWindow }

    private var fraction: Double? {
        guard let tokens, let window, window > 0, tokens >= 0 else { return nil }
        return min(Double(tokens) / Double(window), 1)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.md) {
                    summaryCard
                    thresholdsCard
                    if let parts = snapshot?.breakdown?.parts {
                        breakdownCard(parts)
                    }
                    operationsCard
                    if let errorText = store.errorText {
                        TFErrorBanner(errorText, variant: .inline)
                            .padding(.horizontal, TFSpacing.screenHorizontal)
                    }
                }
                .padding(.vertical, TFSpacing.md)
            }
            .tfScreenBackground()
            .navigationTitle("Контекст")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task {
                if store.resources == nil { await store.load(chatID: chatID) }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var summaryCard: some View {
        TFCard {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Занятое окно").tfText(.title)
                    Spacer(minLength: 0)
                    if let tokens, let window {
                        Text("\(ChatContextSnapshot.compact(tokens)) из \(ChatContextSnapshot.compact(window))")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                    } else {
                        Text("Нет замера").tfText(.action).foregroundStyle(Color.tfSub)
                    }
                }
                if let fraction {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.22))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: max(geometry.size.width * fraction, 3))
                        }
                    }
                    .frame(height: 6)
                    .accessibilityLabel("Занято \(Int((fraction * 100).rounded())) процентов окна")
                }
                Text(measuredText)
                    .tfText(.action)
                    .foregroundStyle(Color.tfSub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private var measuredText: String {
        if store.isLoading && store.resources == nil { return "Спрашиваю сервер…" }
        guard let context, context.status == "measured", let measuredAt = context.measuredAt else {
            return "Сервер не подтвердил замер: цифры не подставляю"
        }
        return "Измерено: \(measuredAt)"
    }

    private var thresholdsCard: some View {
        TFCard {
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                Text("Сжатие").tfText(.title)
                if let compaction = context?.compaction, compaction.isConfirmed,
                   let high = compaction.highTokens, let low = compaction.lowTokens {
                    Text("Порог: \(ChatContextSnapshot.compact(high)) · цель после сжатия: \(ChatContextSnapshot.compact(low))")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                    if let safe = compaction.safeInputTokens {
                        Text("Безопасный ввод: \(ChatContextSnapshot.compact(safe))")
                            .tfText(.action)
                            .foregroundStyle(Color.tfSub)
                    }
                } else {
                    Text("Границы сжатия не измерены — сервер их не подтвердил")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                }
                if let reason = context?.compaction.reason, context?.compaction.fits == false {
                    Text(reason).tfText(.action).foregroundStyle(Color.tfRed)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private func breakdownCard(_ parts: [ChatContextBreakdown.Part]) -> some View {
        TFCard(padding: 0, bordered: true) {
            VStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    if index > 0 { TFDivider(inset: 16) }
                    TFListRow(
                        icon: "chart.bar",
                        iconStyle: .plain,
                        title: part.title,
                        subtitle: ChatContextSnapshot.compact(part.tokens)
                    )
                }
            }
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }

    private var operationsCard: some View {
        VStack(spacing: TFSpacing.sm) {
            TFButton("Сжать сессию", icon: "minimize-2", variant: .outline) {
                Task { await store.compact(chatID: chatID, roleID: roleID) }
            }
            .disabled(store.busyOperation != nil)
            .accessibilityIdentifier("chat.context.compact")

            TFButton("Новая сессия", icon: "rotate-ccw", variant: .outline) {
                Task { await store.startNewSession(chatID: chatID, roleID: roleID) }
            }
            .disabled(store.busyOperation != nil)
            .accessibilityIdentifier("chat.context.newSession")

            TFButton("Обновить замер", icon: "arrow.clockwise", variant: .secondary) {
                Task { await store.load(chatID: chatID) }
            }
            .disabled(store.isLoading)
            .accessibilityIdentifier("chat.context.refresh")
        }
        .padding(.horizontal, TFSpacing.screenHorizontal)
    }
}
