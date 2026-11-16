import Foundation

/// Статус отдельного блока. Терминальный статус сообщения с ещё
/// стримящимися блоками здесь отдельно не моделируется — это контракт
/// первой части.
public enum MessageBlockStatusV1: String, Equatable, Sendable {
    case streaming
    case complete
}

/// Блок сообщения v1. `text` — канонический Markdown сервера плюс готовая
/// серверная разметка `render_blocks`; клиент её не разбирает и не подменяет
/// своим парсером. Любой другой тип сохраняется целиком в `data` без
/// исполнения.
public struct MessageBlockV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    public let type: String
    public let revision: Int
    public let status: MessageBlockStatusV1
    public let format: String?
    public let content: String?
    public let renderBlocks: [JSONValue]?
    public let data: JSONValue?

    public init(
        blockID: String,
        type: String,
        revision: Int,
        status: MessageBlockStatusV1,
        format: String? = nil,
        content: String? = nil,
        renderBlocks: [JSONValue]? = nil,
        data: JSONValue? = nil
    ) {
        self.blockID = blockID
        self.type = type
        self.revision = revision
        self.status = status
        self.format = format
        self.content = content
        self.renderBlocks = renderBlocks
        self.data = data
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let blockID = MessageV1Validation.nonBlankString(object["block_id"]),
              let type = MessageV1Validation.nonBlankString(object["type"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let statusText = object["status"]?.stringValue,
              let status = MessageBlockStatusV1(rawValue: statusText)
        else { return nil }

        if type == "text" {
            guard object["format"]?.stringValue == "markdown",
                  let content = object["content"]?.stringValue,
                  let renderBlocks = object["render_blocks"]?.arrayValue,
                  renderBlocks.allSatisfy({ $0.objectValue != nil }),
                  MessageV1JSONPayload.isValid(.array(renderBlocks))
            else { return nil }

            self.init(
                blockID: blockID,
                type: type,
                revision: revision,
                status: status,
                format: "markdown",
                content: content,
                renderBlocks: renderBlocks
            )
            return
        }

        guard let data = object["data"], data.objectValue != nil,
              MessageV1JSONPayload.isValid(data) else { return nil }

        self.init(
            blockID: blockID,
            type: type,
            revision: revision,
            status: status,
            data: data
        )
    }
}
