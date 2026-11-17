import Foundation
import NewChatCore

/// Каноническая сохранённая реплика v1, пришедшая в поле `message_v1` вместе
/// с прежними `text`/`blocks` (сервер, 17.11.2026).
///
/// Обёртка не рисует и ничего не решает: она ОДИН раз при декодировании
/// `RoleChatMessage` разбирает настоящее `NewChatCore.ChatMessageV1` и заранее
/// строит строки моста `ChatMessageV1RenderBridge`, чтобы `View.body` не
/// разбирал JSON на каждом проходе. Невалидное, незнакомое или скалярное
/// значение `message_v1` не роняет старую реплику: `message` и `rows` тогда
/// пустые, и экран идёт прежним путём.
///
/// `rows(conversationID:messageID:)` отдаёт готовые строки только при
/// совпадении канонических идентификаторов с внешними `chat_id`/`id`
/// сообщения — иначе чужой разметке неоткуда взяться. Кэша по тексту и
/// реестра здесь нет, блоки не склеиваются.
public struct RoleChatMessageV1Payload: Decodable, Sendable, Equatable {
    /// Разобранное каноническое сообщение; nil — поле отсутствовало по смыслу
    /// (невалидная схема, тип, обязательные поля).
    public let message: NewChatCore.ChatMessageV1?
    /// Строки нативного рендеринга, построенные заранее в порядке блоков.
    public let rows: [ChatMessageV1RenderRow]

    public init(from decoder: Decoder) throws {
        // Один разбор: JSON → модель приложения → настоящее ядро → строки моста.
        guard let raw = try? JSONValue(from: decoder),
              let canonical = Self.canonicalValue(raw),
              let message = NewChatCore.ChatMessageV1(json: canonical) else {
            self.message = nil
            self.rows = []
            return
        }
        self.message = message
        self.rows = ChatMessageV1RenderBridge.rows(for: message)
    }

    /// Строки только для своего сообщения: канонические ID обязаны совпасть
    /// с внешними `chat_id` и `id`. Без `chat_id` совпадения нет.
    public func rows(conversationID: String?, messageID: String) -> [ChatMessageV1RenderRow] {
        guard let message,
              let conversationID,
              message.conversationID == conversationID,
              message.messageID == messageID
        else { return [] }
        return rows
    }

    /// `JSONValue` приложения → `NewChatCore.JSONValue`. Структурное
    /// преобразование на явном стеке: глубина разметки не ограничена стеком
    /// вызова, Markdown-строка переносится как значение и не разбирается.
    private static func canonicalValue(_ value: JSONValue) -> NewChatCore.JSONValue? {
        enum Task {
            case visit(JSONValue)
            case wrapArray(count: Int)
            case wrapObject(keys: [String])
        }

        var stack: [Task] = [.visit(value)]
        var results: [NewChatCore.JSONValue] = []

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
                var object: [String: NewChatCore.JSONValue] = [:]
                for (key, item) in zip(keys, results.suffix(count)) { object[key] = item }
                results.removeLast(count)
                results.append(.object(object))
            }
        }

        return results.first
    }
}
