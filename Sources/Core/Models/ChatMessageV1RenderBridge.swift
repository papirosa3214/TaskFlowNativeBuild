import Foundation
import NewChatCore
#if DEBUG
import os
#endif

/// Строка нативного рендеринга одного блока канонического сообщения v1.
///
/// Мост не рисует и ничего не исполняет: он лишь переводит канонический блок
/// в то, что уже умеет показывать приложение — Markdown-текст, который
/// раскладывает единственный рендерер. Для типа, которого этот клиент не
/// знает, строки нет вовсе.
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
    /// второго вида содержимого нет, поэтому нет и запасного пути отрисовки.
    public enum Payload: Equatable, Sendable {
        case text(content: String, isStreaming: Bool)
    }

    public let id: Identity
    /// Тип канонического блока как есть (`text`, …).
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
/// Строки есть только у тех блоков, которые экран умеет показать (сейчас —
/// `text`); порядок блоков сохраняется, текст блоков не склеивается. Текст
/// приходит одним Markdown-полем `content`: готовой раскладки сервера в блоке
/// нет, поэтому второго пути отрисовки здесь не появляется. Незнакомый тип
/// строки не даёт и не занимает места в ленте: владельцу внутренности сервера
/// не показываются, в отладочной сборке остаётся одна запись в журнал.
/// Никакого реестра по тексту, кэша, SwiftUI, сети или записи на диск здесь нет.
public enum ChatMessageV1RenderBridge {
    public static func rows(for message: NewChatCore.ChatMessageV1) -> [ChatMessageV1RenderRow] {
        message.blocks.compactMap { block in
            guard let payload = payload(for: block) else { return nil }
            return ChatMessageV1RenderRow(
                id: .init(conversationID: message.conversationID,
                          messageID: message.messageID,
                          blockID: block.blockID),
                blockType: block.type,
                format: block.format,
                status: block.status,
                revision: block.revision,
                payload: payload
            )
        }
    }

    /// `nil` — этот клиент блок не показывает: ни строки, ни заглушки.
    private static func payload(for block: NewChatCore.MessageBlockV1) -> ChatMessageV1RenderRow.Payload? {
        guard block.type == "text" else {
            logUnknownBlock(block)
            return nil
        }

        return .text(content: block.content ?? "",
                     isStreaming: block.status == .streaming)
    }

    /// Диагностика незнакомого блока: только журнал отладочной сборки.
    /// В обычной сборке не делается ничего и не пишется ни одного байта.
    private static func logUnknownBlock(_ block: NewChatCore.MessageBlockV1) {
        #if DEBUG
        Logger(subsystem: "TaskFlow", category: "chat-v1-render")
            .debug("незнакомый блок пропущен: block_id=\(block.blockID, privacy: .public) type=\(block.type, privacy: .public)")
        #endif
    }
}
