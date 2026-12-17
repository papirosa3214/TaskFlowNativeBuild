import SwiftUI

/// Развёрнутая нижняя пилюля: прежняя форма и тот же черновик вопроса.
struct ChatV1QuestionCardView: View {
    /// Чат строки — существующий канонический идентификатор разговора.
    let chatID: String
    let question: ChatQuestion
    let maxHeight: CGFloat
    var onAnswered: () -> Void
    @State private var contentHeight: CGFloat?

    private let api = APIClient()

    var body: some View {
        ScrollView {
            // В пилюле композера — бесхромный вид: тёмная TFCard глушит
            // стекло пилюли, и форма читалась карточкой ленты (17.12.2026).
            RoleQuestionCard(question: question, nativePresentation: true) { answers, note in
                _ = try await api.answerChatQuestion(chatID: chatID,
                                                     questionID: question.id,
                                                     answers: answers,
                                                     note: note)
                onAnswered()
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .frame(height: min(contentHeight ?? maxHeight, maxHeight))
        .scrollBounceBehavior(.basedOnSize)
        .padding(.horizontal, TFSpacing.lg)
        .voiceRoundedSurface(cornerRadius: TFRadius.xl)
        .accessibilityIdentifier("chat.composerQuestion")
    }
}
