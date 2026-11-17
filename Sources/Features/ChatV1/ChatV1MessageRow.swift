import NewChatCore
import SwiftUI

/// Одна реплика чата на ядре v1: блоки сообщения как есть, по порядку.
///
/// Своей разметки вид не добавляет — ни фона, ни рамки, ни оттенка, ни
/// масштаба: текст рисует существующий `RoleReplyMarkdown`. Текст приходит
/// одним Markdown-полем `content`, готовой раскладки в сообщении нет, поэтому
/// путь отрисовки текста один. Блок, которого клиент не знает, строки не даёт
/// и места в ленте не занимает.
struct ChatV1MessageRow: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.message == rhs.message }

    let message: ChatMessageV1

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ForEach(ChatMessageV1RenderBridge.rows(for: message), id: \.id) { row in
                ChatV1BlockView(row: row)
            }
            if let interruption = interruption {
                // Тот же вид, что и у прежнего пути: своего оттенка, фона и
                // кегля строка не заводит.
                ChatInterruptionBadge(
                    interruption: interruption,
                    isPartial: message.partial
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Признак прерывания берётся из статуса серверной строки: `cancelled` —
    /// ход остановлен, `error` — ответ прерван ошибкой. Причина остановки в
    /// контракт сообщения v1 не входит, поэтому вид — общий «Ответ прерван»,
    /// а не догадка об авторе остановки.
    private var interruption: ChatMessageInterruption? {
        switch message.status {
        case .cancelled: return .unknown
        case .error: return .failed
        case .streaming, .complete: return nil
        }
    }
}

/// Один блок сообщения: тип решает, каким небольшим видом его показать.
private struct ChatV1BlockView: View {
    let row: ChatMessageV1RenderRow

    var body: some View {
        switch row.payload {
        case let .text(content, isStreaming):
            if content.isEmpty, isStreaming {
                // Живой ответ начался, текст ещё не пришёл: пустая строка
                // ничего не рисует, приход дельты сам обновит список.
                EmptyView()
            } else {
                ChatV1TextBlockView(content: content, isStreaming: isStreaming)
            }
        case let .widget(propsJSON):
            // Вид виджета не свой: тот же `ChatWidgetView`, что и в прежнем
            // пути, и с тем же JSON. Своего оттенка, фона и рамки у него
            // тоже нет — вид системный.
            ChatWidgetView(json: propsJSON)
        case let .html(html):
            // Та же песочница, что и на прежнем пути, без своих настроек.
            ChatHTMLView(html: html)
        }
    }
}

/// Текстовый блок: Markdown сервера, разложенный единственным рендерером.
private struct ChatV1TextBlockView: View {
    let content: String
    let isStreaming: Bool

    var body: some View {
        RoleReplyMarkdown(text: content, isStreaming: isStreaming)
    }
}
