import Foundation

/// Дельта текстового блока v1: приращение текста (`append_text`) и, не чаще
/// раза в 300 мс, готовая серверная разметка всего накопленного текста блока
/// (`text_blocks`; владелец 19.11.2026 — «тонкий клиент без нагрева»). Разметка
/// приходит целиком, а не куском: телефон заменяет ею показанное, ничего не
/// склеивая. Без неё дельта выглядит ровно как раньше. Лишние ключи
/// принимаются и отбрасываются: недопустимой дельту не делают.
public struct MessageBlockDeltaV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    /// A late subscriber cannot infer the block kind from its text.
    public let blockType: String?
    public let revision: Int
    public let appendText: String
    /// Готовая серверная разметка блока на этот момент, если пришла.
    public let textBlocks: JSONValue?
    /// Хвост текста после разметки на этот момент (владелец 19.11.2026).
    ///
    /// Приходит с каждой дельтой, потому что растёт вместе с текстом: хвост от
    /// прошлой дельты оставил бы последние символы ответа невидимыми.
    public let textTail: String?

    public init(
        blockID: String,
        revision: Int,
        appendText: String,
        textBlocks: JSONValue? = nil,
        textTail: String? = nil,
        blockType: String? = nil
    ) {
        self.blockID = blockID
        self.blockType = blockType
        self.revision = revision
        self.appendText = appendText
        self.textBlocks = textBlocks
        self.textTail = textTail
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let blockID = MessageV1Validation.nonBlankString(object["block_id"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let appendText = object["append_text"]?.stringValue
        else { return nil }

        var textBlocks: JSONValue? = nil
        if case let .array(items)? = object["text_blocks"], items.isEmpty == false {
            textBlocks = .array(items)
        }
        let textTail = object["text_tail"]?.stringValue
        let blockType = object["block_type"]?.stringValue
        if object["block_type"] != nil, blockType != "text", blockType != "thinking" { return nil }

        self.init(
            blockID: blockID,
            revision: revision,
            appendText: appendText,
            textBlocks: textBlocks,
            textTail: textTail,
            blockType: blockType
        )
    }
}
