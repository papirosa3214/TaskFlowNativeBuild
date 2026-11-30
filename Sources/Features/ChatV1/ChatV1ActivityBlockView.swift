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
    /// Полный вывод шага (MAK-160): шторка по идентификатору артефакта.
    @State private var artifact: ToolResultArtifactRequest?

    var body: some View {
        switch row.payload {
        case let .step(title, state, detail, output):
            VStack(alignment: .leading, spacing: TFSpacing.xs) {
                RoleLiveStepRow(
                    step: RoleChatLiveStep(
                        id: row.id.blockID,
                        tool: title,
                        detail: detail,
                        status: ChatV1StepPresentation.resolve(state: state, blockStatus: row.status).legacyStatus
                    ),
                    showsDetail: true
                )
                stepFullOutput(output: output, detail: detail)
            }
        case let .thinking(content, collapsed):
            thinkingView(content: content, collapsed: collapsed)
        default:
            EmptyView()
        }
    }

    /// Предел одного результата (MAK-160): в шаге видна только сводка, а
    /// полный вывод лежит на сервере артефактом. Действие есть только когда
    /// ссылка на артефакт правда в ответе шага или в его сводке — без неё
    /// строка шага не меняется. Разбор и шторка — те же, что в комнате роли.
    @ViewBuilder
    private func stepFullOutput(output: String?, detail: String?) -> some View {
        if let artifactID = ToolResultArtifact.id(output: output, detail: detail) {
            TFButton("Полный вывод", icon: "doc.text.magnifyingglass", variant: .secondary) {
                artifact = ToolResultArtifactRequest(id: artifactID)
            }
            .accessibilityIdentifier("chatv1.step.fullOutput")
            .tfSheet(item: $artifact) { request in
                ToolResultArtifactSheet(artifactID: request.id)
            }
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
