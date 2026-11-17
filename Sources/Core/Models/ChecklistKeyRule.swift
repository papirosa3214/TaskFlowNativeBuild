import Foundation

/// Ключи отметки чек-листа — ровно те, что считает сервер
/// (`server/src/lib/chatChecklist.ts:46-60`).
///
/// Одно место правила на весь клиент: и прежний путь (`ChecklistKey` рядом с
/// виджетом), и лента v1 (`ChatV1ChecklistKey`) берут отсюда выбор поля, обрезку
/// значения и номер строкой. Копий правила нет — иначе клиент и сервер
/// разошлись бы молча, и расхождение выглядело бы так: галочка встаёт чужому
/// пункту.
///
/// Что именно делает сервер:
///
/// ```ts
/// const short = (value, max = 80) => String(value ?? "").trim().slice(0, max);
/// const widgetKey = short(obj.id ?? obj.key ?? obj.widget_id) || String(position);
/// const key = short(item.key ?? item.id) || String(index);
/// ```
///
/// Три подробности, которые легко потерять:
///
/// * `??` не переходит к следующему полю, если предыдущее пришло пустым:
///   `{"id": "", "key": "x"}` даёт НЕ «x», а номер блока. Поэтому «поля нет»
///   (`nil`) и «поле пришло пустым» (`""`) здесь разные значения;
/// * значение ключа обрезается до 80 символов (подпись пункта — 300,
///   заголовок виджета — 200, ключ только 80);
/// * номер — 0-based.
enum ChecklistKeyRule {
    /// Длина ключа у сервера (`short(value, 80)`).
    static let keyLength = 80

    /// Поля ключа виджета в порядке сервера: `id`, `key`, `widget_id`.
    static let widgetFields = ["id", "key", "widget_id"]
    /// Поля ключа пункта в порядке сервера: `key`, `id`.
    static let itemFields = ["key", "id"]

    /// `short` сервера: trim и обрезка до `max`. Пустая строка остаётся
    /// пустой — вызывающий решает, что это значит (у сервера это «взять
    /// номер»).
    static func short(_ value: String?, max: Int = keyLength) -> String {
        guard let value else { return "" }
        return String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
    }

    /// Ключ виджета: первое присутствующее поле из `widgetFields`, обрезанное
    /// до 80; если оно пустое — номер блока строкой.
    ///
    /// - Parameter field: значение поля по имени; `nil` — поля нет либо там
    ///   `null`, `""` — поле есть, но пустое (сервер различает эти случаи).
    /// - Parameter position: номер блока в сообщении, 0-based.
    static func widget(_ field: (String) -> String?, position: String) -> String {
        let key = short(firstField(widgetFields, field))
        return key.isEmpty ? position : key
    }

    /// Ключ пункта: первое присутствующее поле из `itemFields`, обрезанное до
    /// 80; если оно пустое — номер пункта строкой (0-based).
    static func item(_ field: (String) -> String?, index: Int) -> String {
        let key = short(firstField(itemFields, field))
        return key.isEmpty ? String(index) : key
    }

    /// Первое присутствующее поле по порядку сервера; `nil` — не пришло ни
    /// одно (у сервера тогда `short(undefined)` = `""` и берётся номер).
    private static func firstField(_ names: [String], _ field: (String) -> String?) -> String? {
        for name in names {
            if let value = field(name) { return value }
        }
        return nil
    }
}

// MARK: - Поля из разобранного JSON

// Правило выбора значения — только здесь. Как читать поле из дерева
// конкретного разборщика, знает тот, кто передаёт замыкание: у v1 это
// `ChatV1Checklist.swift` над `JSONValue`, у прежнего пути — `ChecklistKey`
// над `WidgetData`. Иначе этот файл тянул бы `NewChatCore` и не собирался в
// стендах, где уже есть свой `JSONValue`.
extension ChecklistKeyRule {
    /// Поле ключа из сырого JSON (`WidgetData.raw`): `NSNull` — «поля нет».
    /// Число печатается как `5`, а не `5.0` — так же, как его печатает сервер
    /// (`String(value)`).
    static func field(_ raw: [String: Any], _ name: String) -> String? {
        guard let value = raw[name], !(value is NSNull) else { return nil }
        switch value {
        case let text as String: return text
        case let number as NSNumber: return numberText(number.doubleValue)
        default: return nil
        }
    }

    /// Число как строка ключа: `5`, а не `5.0`.
    static func numberText(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(value)
    }
}
