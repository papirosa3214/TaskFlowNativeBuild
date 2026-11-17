import SwiftUI

/// Таблица канонического блока v1: адаптер к существующему `ChatTableView`.
///
/// Своего вида у таблицы нет — ни фона, ни рамки, ни шрифта: всё это рисует
/// прежний `ChatTableView` (`Sources/Chat/Output/RoleReplyMarkdown.swift`).
/// Здесь только приведение канонических строк к уже существующей модели
/// `ChatTable` (`Sources/Chat/Feed/ChatRichContent.swift`). Выравнивание
/// читается по той же семантике, что и на прежнем пути: `center` — центр,
/// `trailing` — вправо, остальное — влево. Ячейки не нормализуются, строки
/// не пересортировываются и не добиваются до ширины шапки: прежний вид
/// сам пропускает лишние колонки и безопасно показывает короткие строки.
struct ChatV1TableBlockView: View {
    let header: [String]
    let align: [String]?
    let rows: [[String]]

    var body: some View {
        ChatTableView(
            table: ChatTable(
                header: header,
                alignments: (align ?? []).map(Self.alignment),
                rows: rows
            ),
            color: .tfChatText
        )
    }

    /// Строки выравнивания — как у прежнего блока таблицы: новых имён не
    /// выдумываем, неизвестное значение остаётся выравниванием по левому краю.
    private static func alignment(_ raw: String) -> ChatTable.Alignment {
        switch raw {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }
}
