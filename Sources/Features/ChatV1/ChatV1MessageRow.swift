import NewChatCore
import SwiftUI

/// Одна реплика чата на ядре v1: блоки сообщения как есть, по порядку.
///
/// Своей разметки вид не добавляет — ни фона, ни рамки, ни оттенка, ни
/// масштаба: текст рисует существующий `RoleReplyMarkdown`, незнакомый блок —
/// нейтральная строка. Текст приходит одним Markdown-полем `content`, готовой
/// раскладки в сообщении нет, поэтому путь отрисовки текста один.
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
        case let .text(content, isStreaming):
            if content.isEmpty, isStreaming {
                // Живой ответ начался, текст ещё не пришёл: пустая строка
                // ничего не рисует, приход дельты сам обновит список.
                EmptyView()
            } else {
                ChatV1TextBlockView(content: content, isStreaming: isStreaming)
            }
        case let .unsupported(type, _):
            ChatV1UnknownBlockView(type: type)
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

/// Блок, которого этот клиент пока не знает: нейтральная строка вместо
/// пустоты и вместо попытки разобрать данные как текст.
private struct ChatV1UnknownBlockView: View {
    let type: String

    var body: some View {
        Text("Блок «\(type)» этот клиент пока не показывает")
            .tfText(.meta)
    }
}
