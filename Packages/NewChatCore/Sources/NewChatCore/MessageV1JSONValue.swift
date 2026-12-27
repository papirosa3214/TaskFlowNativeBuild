import Foundation

/// Обратное направление к `init(json:)`: сообщение v1 → дерево JSON → байты.
///
/// Зачем это в ядре: живой ответ сохраняется на телефоне черновиком
/// (`chat_v1_draft`, `Sources/Core/Store/LocalDatabase.swift`), и после
/// перезапуска лента обязана собраться из базы **тем же** декодером, каким
/// разбирается провод. Своя запись тела где-то на стороне хранилища означала бы
/// второе представление сообщения — ровно то, что §5 `ARCHITECTURE-v1.md`
/// запрещает.
///
/// На провод это не идёт: сервер тело сообщения от телефона не принимает, а
/// события v1 телефон только читает (`MessageEventPayloadV1` строится на
/// сервере).
///
/// Поле `partial` не пишется: оно есть только у сохранённой строки истории
/// (`projectLegacyMessage.ts`), а черновик — живой ответ, у которого оно всегда
/// `false`. Пустое значение в теле означало бы «в базе лежит не то, что там
/// есть».
public extension ChatMessageV1 {
    var jsonValue: JSONValue {
        .object([
            "schema_version": .number(Double(schemaVersion)),
            "conversation_id": .string(conversationID),
            "message_id": .string(messageID),
            "revision": .number(Double(revision)),
            "event_seq": .number(Double(eventSeq)),
            "role": .string(role.rawValue),
            "status": .string(status.rawValue),
            "origin": origin.jsonValue,
            "blocks": .array(blocks.map(\.jsonValue)),
        ])
    }

    /// Тело для хранения: компактный JSON. `nil` не бывает — сообщение v1
    /// всегда сериализуется (в нём нет чисел вне `Double` и нет циклов).
    var jsonData: Data { jsonValue.encoded() }
}

public extension MessageBlockV1 {
    var jsonValue: JSONValue {
        var object: [String: JSONValue] = [
            "block_id": .string(blockID),
            "type": .string(type),
            "revision": .number(Double(revision)),
            "status": .string(status.rawValue),
        ]
        switch kind {
        case let .text(format, content):
            object["format"] = .string(format)
            object["content"] = .string(content)
            // Готовая серверная разметка текста едет в черновик вместе с
            // блоком: после перезапуска лента строится тем же декодером.
            if let textBlocks { object["text_blocks"] = textBlocks }
            // "" confirms markup covers the whole live block; missing means
            // coverage is unknown. The feed must see the same value as the wire.
            if let textTail { object["text_tail"] = .string(textTail) }

        case let .table(table):
            object["header"] = .array(table.header.map { .string($0) })
            if let align = table.align {
                object["align"] = .array(align.map { .string($0) })
            }
            object["rows"] = .array(
                table.rows.map { row in .array(row.map { .string($0) }) }
            )

        case let .html(html):
            object["html"] = .string(html.html)

        case let .widget(widget):
            object["component"] = .string(widget.component)
            object["props"] = widget.props
            if let widgetIndex = widget.widgetIndex {
                object["widget_index"] = .number(Double(widgetIndex))
            }

        case let .interactive(interactive):
            object["allowed_actions"] = interactive.allowedActions
            if let caption = interactive.caption {
                object["caption"] = .string(caption)
            }

        case let .attachment(attachment):
            object["kind"] = .string(attachment.kind)
            object["url"] = .string(attachment.url)
            if let mime = attachment.mime { object["mime"] = .string(mime) }
            if let size = attachment.size { object["size"] = .number(Double(size)) }
            if let caption = attachment.caption { object["caption"] = .string(caption) }

        case let .step(step):
            object["title"] = .string(step.title)
            object["state"] = .string(step.state)
            if let detail = step.detail { object["detail"] = .string(detail) }
            if let link = step.t3Link { object["t3_link"] = link.jsonValue }

        case let .thinking(thinking):
            object["content"] = .string(thinking.content)
            object["collapsed"] = .bool(thinking.collapsed)

        case let .unknown(data):
            object["data"] = data
        }
        return .object(object)
    }
}

public extension MessageOriginV1 {
    /// Обязательные поля провода пишутся всегда: `nil` — это `null`, а не
    /// отсутствие ключа (`MessageOriginV1.init(json:)` требует ключ).
    var jsonValue: JSONValue {
        .object([
            "kind": .string(kind.rawValue),
            "run_id": runID.map { .string($0) } ?? .null,
            "input_message_id": inputMessageID.map { .string($0) } ?? .null,
        ])
    }
}

public extension JSONValue {
    /// Компактный JSON-текст. Свой писатель, а не `JSONSerialization`: у дерева
    /// своя форма чисел (целое остаётся целым, `1.0` не превращается в `1` с
    /// потерей вида записи), а глубина не упирается в системный лимит 512 —
    /// ровно та причина, по которой `JSONValue` вообще не использует `Codable`
    /// (см. `JSONValue.swift`).
    var textValue: String {
        switch self {
        case let .string(value):
            return JSONValue.quoted(value)
        case let .number(value):
            return JSONValue.numberText(value)
        case let .bool(value):
            return value ? "true" : "false"
        case .null:
            return "null"
        case let .array(items):
            return "[" + items.map(\.textValue).joined(separator: ",") + "]"
        case let .object(object):
            let pairs = object.keys.sorted().map { key in
                JSONValue.quoted(key) + ":" + object[key]!.textValue
            }
            return "{" + pairs.joined(separator: ",") + "}"
        }
    }

    func encoded() -> Data {
        Data(textValue.utf8)
    }

    /// Целое пишется без `.0`: `schema_version` и `revision` в контракте —
    /// целые числа, и разбор на другой стороне проверяет их как целые.
    private static func numberText(_ value: Double) -> String {
        if value.rounded() == value, value >= -9_007_199_254_740_992, value <= 9_007_199_254_740_992 {
            return String(Int64(value))
        }
        return String(value)
    }

    /// Строка в кавычках. Экранируются кавычка, обратная косая черта и
    /// управляющие символы — текст ответа роли содержит переводы строк, а
    /// HTML-блоки содержат что угодно.
    private static func quoted(_ value: String) -> String {
        var result = "\""
        result.reserveCapacity(value.count + 2)
        for character in value.unicodeScalars {
            switch character {
            case "\"":
                result += "\\\""
            case "\\":
                result += "\\\\"
            case "\n":
                result += "\\n"
            case "\r":
                result += "\\r"
            case "\t":
                result += "\\t"
            default:
                if character.value < 0x20 {
                    result += String(format: "\\u%04x", character.value)
                } else {
                    result.unicodeScalars.append(character)
                }
            }
        }
        return result + "\""
    }
}
