import Foundation

/// Вложения сохранённой строки чата v1 — метаданные ВИДА, а не сообщения
/// (`ARCHITECTURE-v1.md` §4.6).
///
/// Сервер уже отдаёт вложения полем строки истории
/// `attachments: [{id, file_name, mime, size}]`. В `blocks_v1` их нет, поэтому
/// лента берёт их из того же `payload` базы, что и остальную строку: второго
/// источника, второго запроса и второй ленты здесь нет.
///
/// Поле в контракт `NewChatCore.ChatMessageV1` не добавляется: wire-контракт,
/// `ChatV1HistoryLoading` и сервер не меняются. Для черновика до подтверждения
/// сервером метаданных нет — пустой список.
///
/// Формат читается типизированно, как и остальная строка (§4.3): разбор идёт
/// в существующую модель `ApiChatAttachment` (`Sources/Core/Models/Attachment.swift`),
/// у неё уже есть ключ `file_name`. Порядок массива сохраняется как есть;
/// поля не переименовываются и не досчитываются.
///
/// Отсутствие ключа, `null` и `[]` — одинаково пустой список. Ошибка разбора
/// самого поля вложений тоже даёт пустой список: вложения — украшение строки и
/// строку не отбрасывают (в отличие от ошибки `blocks_v1`, §4.3).
struct ChatV1MessageAttachmentMetadata: Equatable, Sendable {
    /// Вложения в порядке серверной строки. Пустой массив — их нет.
    let attachments: [ApiChatAttachment]

    init(attachments: [ApiChatAttachment] = []) {
        self.attachments = attachments
    }

    /// Метаданные вложений из сырой сохранённой строки.
    ///
    /// Тело строки читается маленьким `Decodable`-конвертом: своего
    /// JSON-парсера здесь нет. Нет ключа, `null`, `[]` или поле другого
    /// типа — пустой список, а не отказ от строки.
    static func decode(from payload: Data) -> ChatV1MessageAttachmentMetadata {
        let envelope = try? JSONDecoder().decode(Envelope.self, from: payload)
        return ChatV1MessageAttachmentMetadata(attachments: envelope?.attachments ?? [])
    }

    /// Пусто ли поле вложений у строки.
    var isEmpty: Bool { attachments.isEmpty }

    private struct Envelope: Decodable {
        let attachments: [ApiChatAttachment]?
    }
}
