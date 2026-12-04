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
    /// `widget` — `props` ровно как JSON-текст, который читает существующий
    /// `ChatWidgetView(json:)` (имя компонента уже проверено белым списком и
    /// отдельно не хранится); `html` — готовый HTML в ту же песочницу, что и
    /// на прежнем пути; `step`/`thinking` — каноническая нагрузка блока,
    /// которую рисуют прежние виды комнаты роли; `table` — шапка, выравнивание
    /// и строки ровно как в блоке, без переписывания ячеек. Второго вида
    /// текста, виджета, HTML, шага, размышления и таблицы нет, поэтому нет и
    /// запасного пути отрисовки.
    public enum Payload: Equatable, Sendable {
        case text(content: String, isStreaming: Bool)
        case widget(propsJSON: String)
        case html(html: String)
        case step(title: String, state: String, detail: String?, output: String?)
        case thinking(content: String, collapsed: Bool)
        case table(header: [String], align: [String]?, rows: [[String]])
    }

    public let id: Identity
    /// Тип канонического блока как есть (`text`, …).
    public let blockType: String
    /// Формат текста сервера (`markdown`), для прочих блоков — nil.
    public let format: String?
    public let status: NewChatCore.MessageBlockStatusV1
    /// Revision блока отдельным полем: тождество строки от него не зависит.
    public let revision: Int
    /// Готовая серверная разметка текста блока (`text_blocks`), если пришла.
    ///
    /// Решение владельца 19.11.2026 («тонкий клиент без нагрева»): раскладку
    /// готовит сервер, телефон её только рисует. `nil` — старый снимок или
    /// ответ без разметки: такой текст раскладывается один раз со своим
    /// кэшем, а на живом ходе не раскладывается вовсе.
    public let serverBlocks: [ChatServerBlock]?
    /// Хвост текста, которого в разметке ещё нет (`text_tail` сервера).
    /// `nil` — сервер его не прислал; на живом ходе тогда рисуется сам текст.
    public let serverTail: String?
    public let payload: Payload
    public var toolGroup: ChatToolGroup? = nil
}

/// Чистый мост канонических сообщений v1 к экрану.
///
/// Строки есть только у тех блоков, которые экран умеет показать (`text`,
/// `html`, `step`, `thinking`, а из виджетов — компоненты белого списка);
/// порядок блоков сохраняется, текст блоков не склеивается. Текст приходит
/// одним Markdown-полем `content`: готовой раскладки сервера в блоке нет,
/// поэтому второго пути отрисовки здесь не появляется. Незнакомый тип
/// строки не даёт и не занимает места в ленте: владельцу внутренности сервера
/// не показываются, в отладочной сборке остаётся одна запись в журнал.
/// Никакого реестра по тексту, кэша, SwiftUI, сети или записи на диск здесь нет.
public enum ChatMessageV1RenderBridge {
    public static func rows(for message: NewChatCore.ChatMessageV1) -> [ChatMessageV1RenderRow] {
        message.blocks.compactMap { block -> ChatMessageV1RenderRow? in
            let group = ChatToolGroup.decode(block)
            let groupPayload = group.map { ChatMessageV1RenderRow.Payload.step(title: $0.title, state: $0.status, detail: nil, output: nil) }
            guard let payload = groupPayload ?? payload(for: block) else { return nil }
            return ChatMessageV1RenderRow(
                id: .init(conversationID: message.conversationID,
                          messageID: message.messageID,
                          blockID: block.blockID),
                blockType: block.type,
                format: block.format,
                status: block.status,
                revision: block.revision,
                serverBlocks: ChatV1ServerMarkup.blocks(
                    block.textBlocks?.encoded(),
                    key: "\(message.conversationID)|\(message.messageID)|\(block.blockID)|\(block.revision)"
                ),
                serverTail: block.textTail,
                payload: payload,
                toolGroup: group
            )
        }
    }

    /// Подтипы виджета берутся из единственного списка нарисованного —
    /// `AgentComponentRegistry.drawnWidgetKinds`: его же читает
    /// `ChatWidgetView`, поэтому второго перечня (и повода молча разойтись)
    /// здесь нет.
    /// `nil` — этот клиент блок не показывает: ни строки, ни заглушки.
    private static func payload(for block: NewChatCore.MessageBlockV1) -> ChatMessageV1RenderRow.Payload? {
        switch block.kind {
        case let .text(_, content):
            return .text(content: content,
                         isStreaming: block.status == .streaming)
        case let .html(page):
            // `html` уходит строкой в тот же `ChatHTMLView`, что и на прежнем
            // пути: своего вида и своей имитации у v1 нет (§3 документа).
            return .html(html: page.html)
        case let .widget(widget):
            // Белый список (§3 документа): только подтипы, которые
            // `ChatWidgetView` действительно рисует. Список один и тот же —
            // `AgentComponentRegistry.drawnWidgetKinds` — и у вида, и здесь.
            // Имя вне списка — незнакомый подтип или имя из
            // `AgentComponentKind`, которое виджетом не рисуется: заглушки в
            // ленте нет (§1.5).
            guard let kind = AgentComponentRegistry.kind(for: widget.component),
                  AgentComponentRegistry.drawnWidgetKinds.contains(kind)
            else {
                logSkippedBlock(block)
                return nil
            }
            // `props` уходит строкой JSON в тот же виджет, что и на прежнем
            // пути: своего вида и своей имитации у v1 нет (§3 документа).
            // Не сериализуется только то, чего не бывает на проводе v1:
            // не конечное число в `props` (`MessageV1JSONPayload`).
            guard let propsJSON = widget.props.jsonText else {
                logSkippedBlock(block)
                return nil
            }
            return .widget(propsJSON: propsJSON)
        case let .step(step):
            return .step(title: step.title, state: step.state, detail: step.detail, output: step.output)
        case let .thinking(thinking):
            return .thinking(content: thinking.content, collapsed: thinking.collapsed)
        case let .table(table):
            // Таблица уходит теми же строками и тем же выравниванием, что
            // пришли в блоке: ячейки не нормализуются, строки не
            // пересортировываются, второго представления данных нет.
            return .table(header: table.header, align: table.align, rows: table.rows)
        case .interactive, .attachment, .unknown:
            logSkippedBlock(block)
            return nil
        }
    }

    /// Диагностика блока без строки: только журнал отладочной сборки.
    /// В обычной сборке не делается ничего и не пишется ни одного байта.
    private static func logSkippedBlock(_ block: NewChatCore.MessageBlockV1) {
        #if DEBUG
        Logger(subsystem: "TaskFlow", category: "chat-v1-render")
            .debug("блок пропущен: block_id=\(block.blockID, privacy: .public) type=\(block.type, privacy: .public)")
        #endif
    }
}

