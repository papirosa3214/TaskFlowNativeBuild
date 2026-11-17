import Foundation

/// Дельта текстового блока v1: только приращение текста. Разметки в событии
/// нет — текст на проводе существует в одном виде, Markdown (`content`
/// блока), и раскладывает его по строкам единственный рендерер телефона.
/// Лишние ключи, в том числе снятый `render_blocks`, принимаются и
/// отбрасываются: они не делают дельту недопустимой.
public struct MessageBlockDeltaV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    public let revision: Int
    public let appendText: String

    public init(
        blockID: String,
        revision: Int,
        appendText: String
    ) {
        self.blockID = blockID
        self.revision = revision
        self.appendText = appendText
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let blockID = MessageV1Validation.nonBlankString(object["block_id"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let appendText = object["append_text"]?.stringValue
        else { return nil }

        self.init(blockID: blockID, revision: revision, appendText: appendText)
    }
}
