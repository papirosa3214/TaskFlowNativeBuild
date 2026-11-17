import Foundation

/// Статус отдельного блока. Терминальный статус сообщения с ещё
/// стримящимися блоками здесь отдельно не моделируется — это контракт
/// первой части.
public enum MessageBlockStatusV1: String, Equatable, Sendable {
    case streaming
    case complete
}

/// Блок сообщения v1: `block_id`, `type`, `revision`, `status` и ровно одна
/// нагрузка по виду блока (`ARCHITECTURE-v1.md` §3). `text` — единственная
/// форма текста на проводе: канонический Markdown сервера, который телефон
/// раскладывает своим единственным рендерером. Готовой раскладки в блоке нет.
/// Незнакомый тип сохраняется целиком в `data` без исполнения; лишние ключи, в
/// том числе снятый `render_blocks`, принимаются и отбрасываются.
public struct MessageBlockV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    public let type: String
    public let revision: Int
    public let status: MessageBlockStatusV1
    public let kind: MessageBlockKindV1

    public init(
        blockID: String,
        type: String,
        revision: Int,
        status: MessageBlockStatusV1,
        kind: MessageBlockKindV1
    ) {
        self.blockID = blockID
        self.type = type
        self.revision = revision
        self.status = status
        self.kind = kind
    }

    /// Текстовый блок — обычный случай: текст есть всегда, пусть и пустой.
    public init(
        blockID: String,
        revision: Int,
        status: MessageBlockStatusV1,
        text: String
    ) {
        self.init(
            blockID: blockID,
            type: "text",
            revision: revision,
            status: status,
            kind: .text(format: "markdown", content: text)
        )
    }

    /// Текст блока. Пустая строка у блока, который текста не несёт: второй
    /// формы текста нет, и «если пусто — возьмём другое» не предусмотрено.
    public var content: String {
        switch kind {
        case let .text(_, content): content
        case let .thinking(thinking): thinking.content
        case .table, .html, .widget, .interactive, .attachment, .step, .unknown: ""
        }
    }

    /// Формат текста: `markdown` у текстового блока, `nil` у остальных.
    public var format: String? {
        if case let .text(format, _) = kind { return format }
        return nil
    }

    /// Нагрузка незнакомого типа как есть; у известных типов — `nil`.
    public var data: JSONValue? {
        if case let .unknown(data) = kind { return data }
        return nil
    }

    public init?(json: JSONValue) {
        guard case let .object(object) = json,
              let blockID = MessageV1Validation.nonBlankString(object["block_id"]),
              let type = MessageV1Validation.nonBlankString(object["type"]),
              let revision = MessageV1Validation.safeInteger(object["revision"], minimum: 1),
              let statusText = object["status"]?.stringValue,
              let status = MessageBlockStatusV1(rawValue: statusText)
        else { return nil }

        guard let kind = MessageBlockKindV1(type: type, json: json) else { return nil }

        self.init(blockID: blockID, type: type, revision: revision, status: status, kind: kind)
    }
}
