import SwiftUI

/// Карточка вопроса роли в чате v1 (`ARCHITECTURE-v1.md` §4.9).
///
/// Это маленькая обёртка, а не второй вид: карточку целиком рисует прежний
/// `RoleQuestionCard` (`Sources/Chat/Output/RoleQuestionCard.swift`) в своём
/// обычном, не нативном виде. Своих цветов, фонов и рамок здесь нет.
///
/// Ответ уходит существующим `APIClient.answerChatQuestion(chatID:questionID:answers:note:)`.
/// Сервер в ответ на действие владельца транслирует только его сообщение, а не
/// обновлённую строку вопроса (ограничение записано в §4.9), поэтому после
/// успешного ответа история перечитывается: статус `open → answered` приходит
/// из того же `payload` строки, а карточка, как и в прежней комнате, уступает
/// место тексту.
struct ChatV1QuestionCardView: View {
    /// Чат строки — существующий канонический идентификатор разговора.
    let chatID: String
    let question: ChatQuestion
    /// Перечитать историю после ответа. Сеть, база и проекция — прежние:
    /// своя функция в экран не добавляется.
    var onAnswered: () async -> Void

    private let api = APIClient()

    var body: some View {
        RoleQuestionCard(question: question, nativePresentation: false) { answers, note in
            _ = try await api.answerChatQuestion(chatID: chatID,
                                                 questionID: question.id,
                                                 answers: answers,
                                                 note: note)
            await onAnswered()
        }
    }
}
