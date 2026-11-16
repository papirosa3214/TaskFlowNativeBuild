import Foundation

/// Дельта текстового блока v1: только приращение текста и, если сервер
/// прислал, готовая разметка. Клиент не собирает и не разбирает Markdown:
/// поле `render_blocks` сохраняется как есть. Отсутствие поля означает
/// «разметка не изменилась», null не допускается.
public struct MessageBlockDeltaV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    public let revision: Int
    public let appendText: String
    public let renderBlocks: [JSONValue]?

    public init(
        blockID: String,
        revision: Int,
        appendText: String,
        renderBlocks: [JSONValue]? = nil
    ) {
        self.blockID = blockID
        self.revision = revision
        self.appendText = appendText
        self.renderBlocks = renderBlocks
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let blockID = MessageV1Validation.nonBlankString(object["block_id"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let appendText = object["append_text"]?.stringValue
        else { return nil }

        // Поле необязательное: отсутствие сохраняет прежнюю разметку.
        guard let renderValue = object["render_blocks"] else {
            self.init(blockID: blockID, revision: revision, appendText: appendText)
            return
        }

        // null, скаляры и массивы не-объектов запрещены; конечность чисел
        // проверяется итеративно, без рекурсии и без копии общих правил.
        guard let renderBlocks = renderValue.arrayValue,
              renderBlocks.allSatisfy({ $0.objectValue != nil }),
              MessageV1JSONPayload.isValid(.array(renderBlocks))
        else { return nil }

        self.init(
            blockID: blockID,
            revision: revision,
            appendText: appendText,
            renderBlocks: renderBlocks
        )
    }
}
