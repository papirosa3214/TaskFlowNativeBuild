import SwiftUI

/// Развёрнутая нижняя пилюля: прежняя форма и тот же черновик вопроса.
struct ChatV1QuestionCardView: View {
    /// Чат строки — существующий канонический идентификатор разговора.
    let chatID: String
    let question: ChatQuestion
    var submit: (([ChatQuestionAnswerEntry], String?) async throws -> Void)? = nil
    var onAnswered: () -> Void

    private let api = APIClient()

    var body: some View {
        // Как секретная панель пилюли: форма вписана в карточку пилюли,
        // места не хватает — карточка растёт по высоте, а не режет текст
        // внутренним скроллом с потолком (17.12.2026).
        RoleQuestionCard(question: question, nativePresentation: true) { answers, note in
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
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, TFSpacing.lg)
        .padding(.vertical, TFSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
        .accessibilityIdentifier("chat.composerQuestion")
    }
}
