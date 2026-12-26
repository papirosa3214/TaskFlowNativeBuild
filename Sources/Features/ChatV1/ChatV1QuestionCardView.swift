import SwiftUI

/// Развёрнутая нижняя пилюля: прежняя форма и тот же черновик вопроса.
struct ChatV1QuestionCardView: View {
    /// Чат строки — существующий канонический идентификатор разговора.
    let chatID: String
    let question: ChatQuestion
    let bodyMaxHeight: CGFloat
    var submit: (([ChatQuestionAnswerEntry], String?) async throws -> Void)? = nil
    var onAnswered: () -> Void

    private let api = APIClient()

    var body: some View {
        // Длинный запрос прокручивается внутри тела, кнопка ответа остаётся снаружи.
        RoleQuestionCard(question: question, nativePresentation: true,
                         nativeBodyMaxHeight: bodyMaxHeight) { answers, note in
            if let submit {
                try await submit(answers, note)
            } else {
                _ = try await api.answerChatQuestion(chatID: chatID,
                                                     questionID: question.id,
                                                     answers: answers,
                                                     note: note)
            }
            onAnswered()
        }
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
        .accessibilityIdentifier("chat.composerQuestion")
    }
}
