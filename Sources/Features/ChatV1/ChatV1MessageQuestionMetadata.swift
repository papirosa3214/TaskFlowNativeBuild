import Foundation

/// Вопрос роли из сохранённой строки чата v1 — метаданные ВИДА, а не сообщения
/// (`ARCHITECTURE-v1.md` §4.9).
///
/// Сервер уже отдаёт вопрос полем строки истории `question: {id, status,
/// questions, answer, created_at}`. В `blocks_v1` его нет: блоки собираются из
/// текста ответа. Это поле остаётся частью истории; композер использует
/// снимок сервера, а историю читает только для совместимости со старой версией.
///
/// Поле в контракт `NewChatCore.ChatMessageV1` не добавляется: wire-контракт,
/// `ChatV1HistoryLoading` не меняется. Для черновика до подтверждения
/// сервером вопроса нет.
///
/// Формат читается типизированно в существующую модель `ChatQuestion`
/// (`Sources/Core/Models/ChatQuestion.swift`), у неё уже есть терпимый
/// `Decodable`. Отсутствие ключа, `null` и поле другого типа — вопроса нет;
/// строку это не отбрасывает (в отличие от ошибки `blocks_v1`, §4.3).
struct ChatV1MessageQuestionMetadata: Equatable, Sendable {
    /// Разобранный вопрос. `nil` — поля не было, оно `null` или другого типа.
    let question: ChatQuestion?

    init(question: ChatQuestion? = nil) {
        self.question = question
    }

    /// Вопрос из сырой сохранённой строки. Тело читается маленьким
    /// `Decodable`-конвертом: своего JSON-парсера здесь нет.
    static func decode(from payload: Data) -> ChatV1MessageQuestionMetadata {
        let envelope = try? JSONDecoder().decode(Envelope.self, from: payload)
        return ChatV1MessageQuestionMetadata(question: envelope?.question)
    }

    /// Поля вопроса у строки нет.
    var isEmpty: Bool { question == nil }

    /// Вопрос пригоден к карточке: есть идентификатор — по нему уходит ответ —
    /// и хотя бы один вопрос. Пустой `{}` терпимый разбор `ChatQuestion`
    /// превращает в `id ""` и пустой список; такую карточку не рисуем, а
    /// канонический текст строки остаётся на месте.
    static func isAnswerable(_ question: ChatQuestion) -> Bool {
        !question.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !question.questions.isEmpty
    }

    var isAnswerable: Bool { question.map(Self.isAnswerable) ?? false }

    /// Карточку показывает только открытый, ещё не отвеченный вопрос с
    /// пригодной структурой (`ARCHITECTURE-v1.md` §4.9).
    var isOpenAnswerable: Bool {
        guard let question else { return false }
        return question.status == "open"
            && !question.isAnswered
            && Self.isAnswerable(question)
    }

    private struct Envelope: Decodable {
        let question: ChatQuestion?
    }
}


/// Единственная интерактивная форма в комнате, без поиска по живому тексту.
struct ChatV1ComposerQuestion: Decodable, Equatable, Sendable {
    struct Snapshot: Decodable, Equatable, Sendable {
        let pending: ChatV1ComposerQuestion?

        // chat:new carries the committed server row; an older empty HTTP
        // snapshot must not hide a newly opened question.
        func afterLiveMessage(_ item: ChatV1ComposerQuestion,
                              excluding submitted: Set<String>, canAnswer: Bool) -> Self {
            guard canAnswer, !item.messageID.isEmpty else { return self }
            let metadata = ChatV1MessageQuestionMetadata(question: item.question)
            if metadata.isOpenAnswerable, !submitted.contains(item.question.id) {
                return .init(pending: item)
            }
            if ["answered", "expired", "cancelled"].contains(item.question.status),
               pending?.question.id == item.question.id, pending?.messageID == item.messageID {
                return .init(pending: nil)
            }
            return self
        }
    }

    enum CodingKeys: String, CodingKey {
        case messageID = "message_id"
        case question
    }
    let messageID: String
    let question: ChatQuestion

    static func open(in snapshot: [Self]) -> [Self] {
        var seen = Set<String>()
        return snapshot.filter {
            ChatV1MessageQuestionMetadata(question: $0.question).isOpenAnswerable
                && seen.insert($0.question.id).inserted
        }
    }

    /// Явный пустой снимок сервера закрывает форму, даже если локальная лента
    /// ещё отстаёт. История нужна только для сервера без поля question_state.
    static func pending(server: Snapshot?, history: @autoclosure () -> [Self],
                        excluding submitted: Set<String>, canAnswer: Bool) -> Self? {
        guard canAnswer else { return nil }
        guard let server else { return next(in: history(), excluding: submitted, canAnswer: true) }
        guard let item = server.pending, !submitted.contains(item.question.id),
              !item.messageID.isEmpty,
              ChatV1MessageQuestionMetadata(question: item.question).isOpenAnswerable else {
            // Пустой серверный снимок может отставать от живой ленты:
            // открытый вопрос из истории важнее пустого снимка, иначе
            // форма остаётся карточкой в ленте вместо пилюли (17.12.2026).
            return next(in: history(), excluding: submitted, canAnswer: true)
        }
        return item
    }

    static func next(in open: [Self], excluding submitted: Set<String>, canAnswer: Bool) -> Self? {
        guard canAnswer else { return nil }
        return open.first { !submitted.contains($0.question.id) }
    }
}
