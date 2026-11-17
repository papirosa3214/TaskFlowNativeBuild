import SwiftUI

/// Каноническая сохранённая реплика v1 в комнате роли (17.11.2026).
///
/// Рисует уже готовые строки моста `ChatMessageV1RenderBridge`, разобранные
/// один раз при декодировании сообщения: JSON в `body` не трогается, каждая
/// строка живёт под своим `row.id` и подменяется только при смене своего блока.
/// Текст идёт через существующий `RoleReplyMarkdown` — второго способа рисовать
/// ответ нет. Разметка сервера передаётся готовыми `prepared`-кусками, и ключ
/// кэша — разметка блоков (`ChatRichContent.replyCacheKey`), а не текст: у двух
/// одинаковых текстов с разной разметкой кэш не должен слипаться.
///
/// Незнакомый блок — нативная текстовая заглушка с типом; данные блока не
/// превращаются ни в HTML, ни в команды.
struct RoleChatMessageV1Content: View, Equatable {
    let rows: [ChatMessageV1RenderRow]
    let allowsCommands: Bool
    /// Контекст сообщения для отметок checklist-виджета; как и у
    /// `RoleReplyMarkdown`, в сравнении не участвует: ключи и отправка
    /// привязаны к сообщению, а не к тексту блока.
    let checklist: ChecklistSyncContext?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.rows == rhs.rows && lhs.allowsCommands == rhs.allowsCommands
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ForEach(rows, id: \.id) { row in
                switch row.payload {
                case let .text(content, serverBlocks, _):
                    // Сохранённая история — не живой поток: признак незакрытого
                    // блока из прошлого не включает проявление текста.
                    RoleReplyMarkdown(
                        text: content,
                        allowsCommands: allowsCommands,
                        checklist: checklist,
                        prepared: prepared(content: content, serverBlocks: serverBlocks)
                    )
                    .equatable()

                case let .unsupported(type, _):
                    Text("Блок «\(type)» этот клиент пока не показывает")
                        .font(TFFont.caption)
                        .foregroundStyle(Color.tfSub)
                }
            }
        }
    }

    /// Готовая разметка: блоки сервера по ключу из самих блоков; блоков нет —
    /// текст абзацем, без локального разбора Markdown (как `roleChatPrepared`).
    private func prepared(content: String, serverBlocks: [ChatServerBlock]) -> [ChatRichSegment] {
        if !serverBlocks.isEmpty {
            let segments = ChatRichContent.segments(
                fromServer: serverBlocks,
                key: ChatRichContent.replyCacheKey(serverBlocks)
            )
            if !segments.isEmpty { return segments }
        }
        guard !content.isEmpty else { return [] }
        return [.document([NoteBlock(kind: .paragraph, runs: [RichRun(text: content)])], chars: content.count)]
    }
}
