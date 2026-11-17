import Foundation
import NewChatCore

/// Строка нативного рендеринга одного блока канонического сообщения v1.
///
/// Мост не рисует и ничего не исполняет: он лишь переводит канонический блок
/// в то, что уже умеет показывать приложение — Markdown-текст, который
/// раскладывает единственный рендерер, либо безопасную заглушку для типа,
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

    /// Содержимое строки. `text` — канонический Markdown сервера как есть;
    /// `unsupported` — исходные данные незнакомого блока, которые экран
    /// заменит заглушкой. HTML из `data` не строится.
    public enum Payload: Equatable, Sendable {
        case text(content: String, isStreaming: Bool)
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

/// Чистый мост канонических сообщений v1 к экрану.
///
/// Один блок сообщения — одна строка, порядок блоков сохраняется, текст блоков
/// не склеивается. Текст приходит одним Markdown-полем `content`: готовой
/// раскладки сервера в блоке нет, поэтому второго пути отрисовки здесь не
/// появляется. Неизвестный тип не роняет всё сообщение: строка становится
/// `unsupported` с исходными данными, а не теряется молча. Никакого реестра
/// по тексту, кэша, SwiftUI, сети или записи на диск здесь нет.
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

        return .text(content: block.content ?? "",
                     isStreaming: block.status == .streaming)
    }
}
