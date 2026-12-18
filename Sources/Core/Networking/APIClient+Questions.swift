import Foundation

public extension APIClient {
    /// Ответ по номеру вопроса, без чата: вопрос — запись в таблице, чат
    /// лишь место показа.
    func answerQuestion(questionID: String, answers: [ChatQuestionAnswerEntry], note: String? = nil) async throws {
        struct Body: Encodable {
            let answers: [ChatQuestionAnswerEntry]
            let note: String?
        }
        struct Reply: Decodable { let resumed: Bool? }
        let _: Reply = try await request(.post, "/questions/\(questionID)/answer", body: Body(answers: answers, note: note))
    }
}
