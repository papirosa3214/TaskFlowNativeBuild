import NewChatCore
import SwiftUI

/// Композиция прежних видов шага и размышления для строки v1.
///
/// Своего вида, рамок и имитаций нет: `RoleLiveStepRow` и `RoleThinking*` —
/// те же компоненты, что в комнате роли. Каноническую нагрузку моста в
/// предметные модели старой ленты собираем здесь, на границе отрисовки,
/// а не в ядре.
struct ChatV1ActivityBlockView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let row: ChatMessageV1RenderRow
    @State private var thinkingExpanded: Bool?
    /// Шаг раскрыт: владелец видит ответ инструмента прямо в ленте, а не
    /// только ссылку на полный вывод (владелец 30.11.2026).
    @State private var stepExpanded = false
    /// Полный вывод шага (MAK-160): шторка по идентификатору артефакта.
    @State private var artifact: ToolResultArtifactRequest?

    var body: some View {
        switch row.payload {
        case let .step(title, state, detail, output):
            let answer = (output ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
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
                if let link = row.t3Link {
                    NavigationLink(value: AppRoute.t3Thread(hostID: link.hostId, threadID: link.threadId)) {
                        Label("Открыть тред T3 Code", systemImage: "arrow.up.right.square")
                            .tfText(.body).foregroundStyle(Color.tfText)
                    }
                    .buttonStyle(.plain)
                }
                if !answer.isEmpty {
                    // Ответ инструмента открывается здесь же: раньше в ленте v1
                    // его не было вовсе — только ссылка на артефакт, и то не
                    // всегда (владелец 30.11.2026).
                    TFButton(
                        stepExpanded ? "Скрыть ответ" : "Ответ инструмента",
                        icon: "text.alignleft",
                        variant: .secondary
                    ) {
                        withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) { stepExpanded.toggle() }
                    }
                    .accessibilityIdentifier("chatv1.step.answerToggle")
                }
                if stepExpanded, !answer.isEmpty {
                    stepAnswer(answer)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                stepFullOutput(output: output, detail: detail)
            }
        case let .thinking(content, collapsed):
            thinkingView(content: content, collapsed: collapsed)
        default:
            EmptyView()
        }
    }

    /// Ответ инструмента: тот же монокод, что в комнате роли, и та же
    /// возможность выделить текст. Высоко не растёт — прокрутка внутри.
    @ViewBuilder
    private func stepAnswer(_ answer: String) -> some View {
        ScrollView {
            Text(answer)
                .font(.tfChat(.mono, design: .monospaced))
                .foregroundStyle(Color.tfText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(TFSpacing.sm)
        }
        .frame(maxHeight: 180)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: TFRadius.md))
        .overlay(
            RoundedRectangle(cornerRadius: TFRadius.md).strokeBorder(Color.tfStroke, lineWidth: 1)
        )
        .accessibilityIdentifier("chatv1.step.answer")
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
            // Ключевая фраза живого размышления — рядом со словом «Думает».
            RoleThinkingLiveRow(
                thinking: thinking,
                startsExpanded: !collapsed,
                phrase: ThinkingPhrase.live(content)
            )
        } else {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Button {
                    withAnimation(TFMotion.animation(TFMotion.standard, reduceMotion: reduceMotion)) { thinkingExpanded = !expanded }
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
