import Foundation
import NewChatCore

/// Строка нативного рендеринга одного блока канонического сообщения v1.
///
/// Мост не рисует и ничего не исполняет: он лишь переводит канонический блок
/// в то, что уже умеет показывать приложение — канонический текст плюс готовые
/// серверные блоки (`ChatServerBlock`), либо безопасную заглушку для типа,
/// которого этот клиент не знает.
public struct ChatMessageV1RenderRow: Equatable, Sendable {
    /// Тождество строки — пара идентификаторов сообщения и идентификатор блока.
    /// Ни текст, ни revision, ни хеш в тождество не входят; `Hashable` нужен
    /// только спискам SwiftUI, решение о совпадении принимают сами поля.
    public struct Identity: Hashable, Sendable {
        public let conversationID: String
        public let messageID: String
        public let blockID: String

        public init(conversationID: String, messageID: String, blockID: String) {
            self.conversationID = conversationID
            self.messageID = messageID
            self.blockID = blockID
        }
    }

    /// Содержимое строки. `text` — канонический Markdown сервера и его готовая
    /// разметка; `unsupported` — исходные данные незнакомого или не разобранного
    /// блока, которые экран позже заменит заглушкой. HTML из `data` не строится.
    public enum Payload: Equatable, Sendable {
        case text(content: String, serverBlocks: [ChatServerBlock], isStreaming: Bool)
        case unsupported(type: String, data: NewChatCore.JSONValue?)
    }

    public let id: Identity
    /// Тип канонического блока как есть (`text`, `chart_v7`, …).
    public let blockType: String
    /// Формат текста сервера (`markdown`), для прочих блоков — nil.
    public let format: String?
    public let status: NewChatCore.MessageBlockStatusV1
    /// Revision блока отдельным полем: тождество строки от него не зависит.
    public let revision: Int
    public let payload: Payload
}

/// Чистый мост канонических сообщений v1 к существующей серверной разметке.
///
/// Один блок сообщения — одна строка, порядок блоков сохраняется, текст блоков
/// не склеивается. Текстовая разметка не разбирается заново: `render_blocks`
/// декодируются существующим `ChatServerBlock.init(from:)`. Неизвестный или
/// битый элемент не роняет всё сообщение: строка становится `unsupported` с
/// исходными данными, а не теряется молча. Никакого реестра по тексту, кэша,
/// SwiftUI, сети или записи на диск здесь нет.
public enum ChatMessageV1RenderBridge {
    public static func rows(for message: NewChatCore.ChatMessageV1) -> [ChatMessageV1RenderRow] {
        message.blocks.map { block in
            ChatMessageV1RenderRow(
                id: .init(conversationID: message.conversationID,
                          messageID: message.messageID,
                          blockID: block.blockID),
                blockType: block.type,
                format: block.format,
                status: block.status,
                revision: block.revision,
                payload: payload(for: block)
            )
        }
    }

    private static func payload(for block: NewChatCore.MessageBlockV1) -> ChatMessageV1RenderRow.Payload {
        guard block.type == "text" else {
            // Тип, которого клиент не знает, остаётся данными; ничего не исполняем.
            return .unsupported(type: block.type, data: block.data)
        }

        let renderBlocks = block.renderBlocks ?? []
        var serverBlocks: [ChatServerBlock] = []
        serverBlocks.reserveCapacity(renderBlocks.count)
        for element in renderBlocks {
            guard let decoded = serverBlock(from: element) else {
                // Битый подготовленный элемент: сохраняем исходный массив целиком,
                // чтобы экран мог показать заглушку, а не потерять разметку тихо.
                return .unsupported(type: block.type, data: .array(renderBlocks))
            }
            serverBlocks.append(decoded)
        }

        return .text(content: block.content ?? "",
                     serverBlocks: serverBlocks,
                     isStreaming: block.status == .streaming)
    }

    /// Один готовый серверный элемент через существующий декодер блоков.
    private static func serverBlock(from element: NewChatCore.JSONValue) -> ChatServerBlock? {
        guard let value = applicationValue(element) else { return nil }
        return ChatServerBlock.list(from: [value])?.first
    }

    /// `NewChatCore.JSONValue` → модель приложения. Обход на явном стеке:
    /// глубина разметки сервера не ограничена стеком вызова. Markdown-строка
    /// переносится как значение и не разбирается.
    private static func applicationValue(_ value: NewChatCore.JSONValue) -> JSONValue? {
        enum Task {
            case visit(NewChatCore.JSONValue)
            case wrapArray(count: Int)
            case wrapObject(keys: [String])
        }

        var stack: [Task] = [.visit(value)]
        var results: [JSONValue] = []

        while let task = stack.popLast() {
            switch task {
            case .visit(let node):
                switch node {
                case .string(let text): results.append(.string(text))
                case .number(let number):
                    guard number.isFinite else { return nil }
                    results.append(.number(number))
                case .bool(let flag): results.append(.bool(flag))
                case .null: results.append(.null)
                case .array(let items):
                    stack.append(.wrapArray(count: items.count))
                    for item in items.reversed() { stack.append(.visit(item)) }
                case .object(let object):
                    let keys = object.keys.sorted()
                    stack.append(.wrapObject(keys: keys))
                    for key in keys.reversed() {
                        if let item = object[key] { stack.append(.visit(item)) }
                    }
                }

            case .wrapArray(let count):
                let items = Array(results.suffix(count))
                results.removeLast(count)
                results.append(.array(items))

            case .wrapObject(let keys):
                let count = keys.count
                var object: [String: JSONValue] = [:]
                for (key, item) in zip(keys, results.suffix(count)) { object[key] = item }
                results.removeLast(count)
                results.append(.object(object))
            }
        }

        return results.first
    }
}
