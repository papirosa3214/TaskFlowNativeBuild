import Foundation

/// Программа OpenUI Lang для таблицы сообщения.
///
/// Владелец 12.12.2026: таблицы чата рисует официальный SDK OpenUI, а не
/// прежний `ChatTableView`. SDK принимает компонент `Table` программой:
/// первая позиция — заголовки, вторая — строки ячеек. Строки и числа
/// закодированы как JSON-строки, поэтому кавычки, переводы строк и юникод
/// серверных ячеек не ломают программу (спека языка, section 1.3: строки в
/// двойных кавычках с JSON-экранированием).
///
/// Здесь нет разметки и вида: только текст программы. Сборка экрана —
/// `ChatV1TableBlockView`.
public enum ChatV1TableProgram {
    /// `root = Table([...], [[...]])` ровно из серверных шапки и строк.
    /// Выравнивание SDK считает само по содержимому ячеек, поэтому серверный
    /// `align` в программу не входит.
    public static func make(header: [String], rows: [[String]]) -> String {
        let heads = header.map(jsonString).joined(separator: ",")
        let lines = rows.map { row in
            "[" + row.map(jsonString).joined(separator: ",") + "]"
        }.joined(separator: ",")
        return "root = Table([\(heads)],[\(lines)])"
    }

    /// Строка как JSON-литерал в двойных кавычках.
    static func jsonString(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
