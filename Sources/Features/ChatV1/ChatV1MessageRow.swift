import NewChatCore
import SwiftUI

/// Одна реплика чата на ядре v1: блоки сообщения как есть, по порядку.
///
/// Своей разметки вид не добавляет — ни фона, ни рамки, ни оттенка, ни
/// масштаба: текст рисует существующий `RoleReplyMarkdown` (серверная
/// разметка), незнакомый блок — нейтральная строка. Текст не разбирается:
/// `content` и `render_blocks` приходят готовыми.
struct ChatV1MessageRow: View, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.message == rhs.message }

    let message: ChatMessageV1

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ForEach(ChatMessageV1RenderBridge.rows(for: message), id: \.id) { row in
                ChatV1BlockView(row: row)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Один блок сообщения: тип решает, каким небольшим видом его показать.
private struct ChatV1BlockView: View {
    let row: ChatMessageV1RenderRow

    var body: some View {
        switch row.payload {
        case let .text(content, serverBlocks, isStreaming):
            if content.isEmpty, serverBlocks.isEmpty, isStreaming {
                // Живой ответ начался, текст ещё не пришёл: пустая строка
                // ничего не рисует, приход дельты сам обновит список.
                EmptyView()
            } else {
                ChatV1TextBlockView(content: content, serverBlocks: serverBlocks, isStreaming: isStreaming)
            }
        case let .unsupported(type, _):
            ChatV1UnknownBlockView(type: type)
        }
    }
}

/// Текстовый блок: готовый Markdown сервера и его готовая разметка.
private struct ChatV1TextBlockView: View {
    let content: String
    let serverBlocks: [ChatServerBlock]
    let isStreaming: Bool

    var body: some View {
        RoleReplyMarkdown(text: content, isStreaming: isStreaming, serverBlocks: serverBlocks)
    }
}

/// Блок, которого этот клиент пока не знает: нейтральная строка вместо
/// пустоты и вместо попытки разобрать данные как текст.
private struct ChatV1UnknownBlockView: View {
    let type: String

    var body: some View {
        Text("Блок «\(type)» этот клиент пока не показывает")
            .tfText(.meta)
    }
}
