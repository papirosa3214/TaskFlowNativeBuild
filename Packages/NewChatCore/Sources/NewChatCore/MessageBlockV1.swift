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
/// форма текста на проводе: канонический Markdown сервера в `content`.
///
/// Готовая серверная раскладка этого текста (`text_blocks`, решение владельца
/// 19.11.2026 «разметку готовит сервер, телефон только рисует») едет рядом с
/// `content` как есть, деревом JSON: телефон не разбирает Markdown на живом
/// ходу, а рисует эти блоки. Поле необязательное — снимок без разметки
/// допустим, и тогда текст раскладывается один раз со своим кэшем.
/// Незнакомый тип сохраняется целиком в `data` без исполнения; снятый
/// `render_blocks` принимается и отбрасывается.
public struct MessageBlockV1: Equatable, Sendable, JSONValueDecodable {
    public let blockID: String
    public let type: String
    public let revision: Int
    public let status: MessageBlockStatusV1
    public let kind: MessageBlockKindV1
    /// Готовая серверная разметка текста (`ChatBlock[]` сервера), если пришла.
    public let textBlocks: JSONValue?
    /// Хвост текста, которого в разметке ещё нет (владелец 19.11.2026).
    ///
    /// Разметку сервер присылает не чаще раза в 300 мс, а текст растёт каждым
    /// куском: без хвоста телефон, рисуя только разметку, терял конец ответа.
    /// `nil` — сервер хвоста не прислал (старый снимок): на живом ходе тогда
    /// рисуется сам текст, а не разметка, чтобы ни один символ не пропал.
    public let textTail: String?

    public init(
        blockID: String,
        type: String,
        revision: Int,
        status: MessageBlockStatusV1,
        kind: MessageBlockKindV1,
        textBlocks: JSONValue? = nil,
        textTail: String? = nil
    ) {
        self.blockID = blockID
        self.type = type
        self.revision = revision
        self.status = status
        self.kind = kind
        self.textBlocks = textBlocks
        self.textTail = textTail
    }

    /// Текстовый блок — обычный случай: текст есть всегда, пусть и пустой.
    public init(
        blockID: String,
        revision: Int,
        status: MessageBlockStatusV1,
        text: String,
        textBlocks: JSONValue? = nil,
        textTail: String? = nil
    ) {
        self.init(
            blockID: blockID,
            type: "text",
            revision: revision,
            status: status,
            kind: .text(format: "markdown", content: text),
            textBlocks: textBlocks,
            textTail: textTail
        )
    }

    /// Тот же блок с другой серверной разметкой: текст, вид и ревизия те же.
    public func with(textBlocks: JSONValue?, textTail: String? = nil) -> MessageBlockV1 {
        MessageBlockV1(
            blockID: blockID,
            type: type,
            revision: revision,
            status: status,
            kind: kind,
            textBlocks: textBlocks,
            textTail: textTail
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

        // Разметка сервера — только у текстового блока и только списком: иначе
        // поле считается отсутствующим, а не «почти разметкой».
        var textBlocks: JSONValue? = nil
        if type == "text", case let .array(items)? = object["text_blocks"], items.isEmpty == false {
            textBlocks = .array(items)
        }

        // Хвост текста после разметки — только у текстового блока и только
        // строкой: иначе поле считается отсутствующим, а не «почти хвостом».
        var textTail: String? = nil
        if type == "text", let tail = object["text_tail"]?.stringValue {
            textTail = tail
        }

        self.init(
            blockID: blockID,
            type: type,
            revision: revision,
            status: status,
            kind: kind,
            textBlocks: textBlocks,
            textTail: textTail
        )
    }
}
