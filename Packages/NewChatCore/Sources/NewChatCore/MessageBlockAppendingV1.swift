import Foundation

/// Приращение одной строки блока v1 по `block.delta`. Схема события одна на
/// все виды (`block_id`, `revision`, `append_text`), типа в дельте нет —
/// поэтому вид берётся у самого блока, и `thinking` не превращается в `text`.
/// Возвращает `nil` для видов, которым дописывать некуда: их дельта уводит за
/// снимком, как и раньше. Содержимое не разбирается, это простое приращение
/// серверной строки (`ARCHITECTURE-v1.md` §4).
public enum MessageBlockAppendingV1 {
    public static func appending(
        _ appendText: String,
        to kind: MessageBlockKindV1
    ) -> MessageBlockKindV1? {
        switch kind {
        case let .text(format, content):
            return .text(format: format, content: content + appendText)
        case let .thinking(thinking):
            return .thinking(
                MessageThinkingV1(
                    content: thinking.content + appendText,
                    collapsed: thinking.collapsed
                )
            )
        case .table, .html, .widget, .interactive, .attachment, .step, .unknown:
            return nil
        }
    }
}
