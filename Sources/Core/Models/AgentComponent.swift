import Foundation

/// Интерфейс от агента одним форматом (AG-UI generative UI, 27.10.2026):
/// роль шлёт имя компонента и данные, телефон рисует по имени свой нативный
/// компонент. Сервер (`server/src/lib/agentComponents.ts`) кладёт
/// `component` в блок ```widget и `components` в блок ```tf-json.
public struct AgentComponent: Decodable, Sendable, Equatable {
    public let name: String
    public let props: JSONValue

    public var kind: AgentComponentKind? { AgentComponentRegistry.kind(for: name) }

    /// Данные компонента строкой JSON — в том виде, что читают виджеты.
    public var propsJSON: String? {
        guard let data = try? JSONEncoder().encode(props) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// Все компоненты, которые умеет рисовать телефон. Одно имя — одна запись,
/// даже если имя приходит и из ```widget, и из ```tf-json (`progress`, `chart`).
public enum AgentComponentKind: String, CaseIterable, Sendable {
    // ```widget
    case weather, metrics, checklist, card
    case statusBoard = "status_board"
    case barsList = "bars_list"
    case chain, ladder, timeline
    case calendarGrid = "calendar_grid"
    case heatmap, compare
    // ```widget и ```tf-json
    case progress, chart
    // Карта и маршрут для визуального плана поездки (05.12.2026).
    case map, route
    // Одноразовый секретный ввод (10.12.2026): блок-конверт, значение живёт
    // вне сообщения и уходит на отдельный маршрут сервера.
    case secretForm = "secret_form"
    // Картинка по ссылке (11.12.2026): у их демо есть фото, у нас не было.
    case image
    // Группы блоков (11.12.2026): панель и вкладки, внутри — те же виджеты.
    case panel, tabs
    // Интерактив (11.12.2026): форма с полями и ряд кнопок-вариантов.
    case form, buttons
    // Серверное действие интеграции (11.12.2026): поля и кнопки приходят
    // с сервера по action_id, клиент ничего не выдумывает.
    case actionForm = "action_form"
    case openui
    // ```tf-json
    case text, heading, list, table, status, diagram, report, handoff, command, link, widget, html
}

/// Реестр «имя → компонент». Добавить компонент — запись в `AgentComponentKind`
/// и ветка в виде, который его рисует.
public enum AgentComponentRegistry {
    public static func kind(for name: String) -> AgentComponentKind? {
        AgentComponentKind(rawValue: name)
    }

    /// Подтипы, которые телефон действительно рисует: ветки
    /// `ChatWidgetView.drawnWidget(for:data:)`. Единственный список такого рода:
    /// по нему маршрутизирует сам вид и из него же берёт белый список мост v1
    /// (`ChatMessageV1RenderBridge`). Второго перечня нет, поэтому подтип,
    /// добавленный в вид, появляется в ленте без правки моста.
    ///
    /// Имена из `AgentComponentKind`, которые виджетом не рисуются (`html`,
    /// `heading`, `report`, …), сюда не входят, хотя знает их тот же реестр.
    public static let drawnWidgetKinds: Set<AgentComponentKind> = [
        .weather, .metrics, .progress, .checklist, .card, .chart,
        .statusBoard, .barsList, .chain, .ladder, .timeline,
        .calendarGrid, .heatmap, .compare, .table,
        .map, .route,
        .secretForm,
        .image,
        .panel, .tabs,
        .form, .buttons,
        .actionForm, .openui,
    ]
}
