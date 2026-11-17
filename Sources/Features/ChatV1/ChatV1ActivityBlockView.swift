import NewChatCore
import SwiftUI

/// Композиция прежних видов шага и размышления для строки v1.
///
/// Своего вида, рамок и имитаций нет: `RoleLiveStepRow` и `RoleThinking*` —
/// те же компоненты, что в комнате роли. Каноническую нагрузку моста в
/// предметные модели старой ленты собираем здесь, на границе отрисовки,
/// а не в ядре.
struct ChatV1ActivityBlockView: View {
    let row: ChatMessageV1RenderRow
    @State private var thinkingExpanded: Bool?

    var body: some View {
        switch row.payload {
        case let .step(title, state, detail):
            RoleLiveStepRow(
                step: RoleChatLiveStep(
                    id: row.id.blockID,
                    tool: title,
                    detail: detail,
                    status: ChatV1StepPresentation.resolve(state: state, blockStatus: row.status).legacyStatus
                ),
                showsDetail: true
            )
        case let .thinking(content, collapsed):
            thinkingView(content: content, collapsed: collapsed)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private func thinkingView(content: String, collapsed: Bool) -> some View {
        let thinking = RoleChatThinking(
            id: row.id.blockID,
            text: content,
            isRunning: row.status == .streaming
        )
        let hasText = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let expanded = thinkingExpanded ?? !collapsed
        if thinking.isRunning {
            RoleThinkingLiveRow(thinking: thinking, startsExpanded: !collapsed)
        } else {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Button {
                    withAnimation(.snappy(duration: 0.28)) { thinkingExpanded = !expanded }
                } label: {
                    RoleThinkingDoneRow(thinking: thinking)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!hasText)
                .accessibilityHint(hasText ? (expanded ? "Скрыть размышления" : "Показать размышления") : "")
                if expanded, hasText {
                    RoleThinkingWindow(text: content)
                }
            }
        }
    }
}

private extension ChatV1StepPresentation {
    var legacyStatus: RoleChatLiveStep.Status {
        switch self {
        case .running: .running
        case .done: .done
        case .error: .error
        }
    }
}
