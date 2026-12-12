import SwiftUI
#if canImport(OpenUI)
import OpenUI
import OpenUIIntelligentUI
#endif

/// Таблица канонического блока v1: рисует официальный SDK OpenUI.
///
/// Владелец 12.12.2026: «переведи таблицы чата на SDK». Раньше блок шёл через
/// `ChatTableView` (`Sources/Chat/Output/RoleReplyMarkdown.swift`), который
/// растягивал колонки своими порогами 220/44pt и переносил ячейки по словам.
/// Теперь серверные шапка и строки превращаются в программу OpenUI Lang
/// (`ChatV1TableProgram`) и рисуются компонентом `Table` библиотеки
/// Intelligent UI: колонка — ширина самого длинного слова плюс отступ,
/// ячейка — одна строка, переполнение по горизонтали листается.
///
/// Своего вида здесь нет, как и раньше: ни фона, ни рамки, ни шрифта.
struct ChatV1TableBlockView: View {
    let header: [String]
    let align: [String]?
    let rows: [[String]]

    var body: some View {
        #if canImport(OpenUI)
        OpenUIView(ChatV1TableProgram.make(header: header, rows: rows), isStreaming: false)
            .openUILibrary(IntelligentUI.library)
        #else
        // Пакет OpenUI не подключён к сборке: честная причина, а не пустое место.
        Text("Пакет OpenUI не подключён к сборке").tfText(.caption).foregroundStyle(Color.tfSub)
        #endif
    }
}
