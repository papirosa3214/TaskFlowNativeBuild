import SwiftUI
import UIKit
import Accessibility

// Конструктор рабочего процесса по образцу React-компонента WorkflowBlueprint
// (WorkflowBlueprint.tsx / @xyflow/react): шапка «Build canvas», полотно с
// точечной сеткой и пульсирующими связями, карточки узлов с шапкой и телом,
// стек соединений справа, панель редактирования под полотном, отмена правки,
// экспорт JSON и восстановление исходного графа.

// MARK: - Модели графа

struct BlueprintNode: Identifiable, Equatable {
    let key: String
    var title: String
    var kind: FactoryNodeKind
    var config: [String: JSONValue]
    var position: CGPoint
    var status: String

    var id: String { key }
    var detail: String { BlueprintText.detail(kind: kind, config: config) }
    var tool: String? { BlueprintText.tool(kind: kind, config: config) }
}

struct BlueprintEdge: Identifiable, Equatable, Hashable {
    let from: String
    let to: String
    var when: String = "on_success"
    var artifactKey: String? = nil

    var id: String { "\(from)->\(to):\(when):\(artifactKey ?? "")" }
}

struct BlueprintSnapshot: Equatable {
    var nodes: [BlueprintNode]
    var edges: [BlueprintEdge]
}

struct BlueprintEditing: Equatable {
    var key: String
    var title: String
    var kind: FactoryNodeKind
    var config: [String: JSONValue]
}

struct BlueprintFocusRequest: Equatable {
    let key: String
    let token: Int
}

// MARK: - Текст узла по виду

enum BlueprintText {
    static func detail(kind: FactoryNodeKind, config: [String: JSONValue]) -> String {
        switch kind {
        case .trigger:
            if let event = string(config["event"]), !event.isEmpty { return "Событие: \(event)" }
            if let events = strings(config["events"]), !events.isEmpty { return "События: \(events.joined(separator: ", "))" }
            return kind.nodeDescription
        case .context:
            if let sources = strings(config["sources"]), !sources.isEmpty { return "Источники: \(sources.joined(separator: ", "))" }
            return kind.nodeDescription
        case .script:
            if let builtin = string(config["builtin"]), !builtin.isEmpty { return "Встроенный скрипт: \(builtin)" }
            if let command = strings(config["command"]), !command.isEmpty { return "Команда: \(command.joined(separator: " "))" }
            return kind.nodeDescription
        case .skill:
            if let skill = string(config["skill_id"]), !skill.isEmpty { return "Навык: \(skill)" }
            return kind.nodeDescription
        case .worker:
            if let instruction = string(config["instruction"]), !instruction.isEmpty { return instruction }
            if let prompt = string(config["prompt"]), !prompt.isEmpty { return prompt }
            if let skill = string(config["skill_id"]), !skill.isEmpty { return "Исполнитель навыка: \(skill)" }
            return kind.nodeDescription
        case .condition:
            return FactoryConditionPresentation.question(config)
        case .text:
            if let text = string(config["text"]), !text.isEmpty { return text }
            return kind.nodeDescription
        case .attachment:
            if let paths = strings(config["paths"]), !paths.isEmpty { return "Файлы: \(paths.joined(separator: ", "))" }
            if let ids = strings(config["attachment_ids"]), !ids.isEmpty { return "Вложения: \(ids.joined(separator: ", "))" }
            return kind.nodeDescription
        case .wait:
            // Сервер берёт больший из сроков: max(seconds, until - now), потолок 5 минут.
            let seconds = number(config["seconds"]).map { Int($0) }
            let until = string(config["until"])?.trimmingCharacters(in: .whitespaces) ?? ""
            if !until.isEmpty { return seconds.map { "До \(until) или \($0) с" } ?? "До \(until)" }
            if let seconds { return "Пауза: \(seconds) с" }
            return kind.nodeDescription
        case .merge:
            if let mode = string(config["mode"]), !mode.isEmpty { return mode == "any" ? "Сливает любую ветку" : "Сливает все ветки" }
            return kind.nodeDescription
        case .loop:
            var parts: [String] = []
            if let builtin = string(config["builtin"]), !builtin.isEmpty { parts.append("скрипт \(builtin)") }
            if let iterations = number(config["max_iterations"]) { parts.append("до \(Int(iterations)) итераций") }
            return parts.isEmpty ? kind.nodeDescription : "Цикл: " + parts.joined(separator: ", ")
        }
    }

    static func tool(kind: FactoryNodeKind, config: [String: JSONValue]) -> String? {
        switch kind {
        case .script:
            if let builtin = string(config["builtin"]), !builtin.isEmpty { return "builtin: \(builtin)" }
            if let command = strings(config["command"]), let first = command.first { return "cmd: \(first)" }
        case .skill, .worker:
            if let skill = string(config["skill_id"]), !skill.isEmpty { return "skill_id: \(skill)" }
            if let preset = string(config["tool_preset"]), !preset.isEmpty { return preset }
        case .condition:
            if let op = string(config["op"]), !op.isEmpty { return "op: \(op)" }
        case .wait:
            if let seconds = number(config["seconds"]) { return "seconds: \(Int(seconds))" }
        case .loop:
            if let builtin = string(config["builtin"]), !builtin.isEmpty { return "builtin: \(builtin)" }
        case .text:
            if let format = string(config["format"]), !format.isEmpty { return "format: \(format)" }
        case .merge:
            if let mode = string(config["mode"]), !mode.isEmpty { return "mode: \(mode)" }
        default:
            return nil
        }
        return nil
    }

    static func conditionLabel(_ raw: String) -> String {
        switch raw {
        case "exists": "заполнено"
        case "not_exists": "не заполнено"
        case "empty": "пустое"
        case "non_empty": "не пустое"
        case "equals": "равно"
        case "not_equals": "не равно"
        case "contains": "содержит"
        case "gt": "больше"
        case "gte": "больше или равно"
        case "lt": "меньше"
        case "lte": "меньше или равно"
        case "matches": "совпадает с шаблоном"
        default: raw
        }
    }

    static func string(_ value: JSONValue?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }

    static func number(_ value: JSONValue?) -> Double? {
        if case .number(let number)? = value { return number }
        if case .string(let text)? = value { return Double(text) }
        return nil
    }

    static func strings(_ value: JSONValue?) -> [String]? {
        if case .array(let items)? = value {
            return items.compactMap { item in
                if case .string(let text) = item { return text }
                return nil
            }
        }
        if case .string(let text)? = value, !text.isEmpty { return [text] }
        return nil
    }
}

// MARK: - Правила графа

struct BlueprintViewportFit {
    let zoom: CGFloat
    let pan: CGSize

    static func calculate(graph: CGRect, visible: CGRect, maxZoom: CGFloat = 1) -> Self? {
        guard !graph.isNull, graph.width > 0, graph.height > 0,
              visible.width > 0, visible.height > 0, maxZoom > 0 else { return nil }
        let zoom = min(maxZoom, min(visible.width / graph.width, visible.height / graph.height))
        return .init(zoom: zoom, pan: CGSize(
            width: visible.midX - graph.midX * zoom,
            height: visible.midY - graph.midY * zoom
        ))
    }
}

enum BlueprintRules {
    static let maxNodes = 20
    static let nodeWidth: CGFloat = TFGraph.nodeWidth
    static let nodeHeight: CGFloat = TFGraph.editorSize.height
    static let snap: CGFloat = 10
    /// Зазор между узлами в раскладке. От него же считается «свободно ли место»
    /// при вставке, чтобы проверка совпадала с тем, что нарисовано.
    static let nodeGapX: CGFloat = 50
    static let nodeGapY: CGFloat = 50
    static let minZoom: CGFloat = TFGraph.zoom.lowerBound
    static let maxZoom: CGFloat = TFGraph.zoom.upperBound

    /// Дубликаты, петли, циклы и входящие в триггер запрещены — как в образце
    /// и на сервере фабрики (`factoryTemplateSchema.ts`).
    static func canConnect(from: String, to: String, nodes: [BlueprintNode], edges: [BlueprintEdge]) -> Bool {
        connectProblem(from: from, to: to, nodes: nodes, edges: edges) == nil
    }

    /// Почему соединить нельзя, человеческим языком. Одна проверка на все
    /// поверхности: полотно подсвечивает цель и говорит причину, форма связей
    /// возвращает ту же причину ошибкой, а не общую фразу.
    static func connectProblem(from: String, to: String, nodes: [BlueprintNode],
                               edges: [BlueprintEdge]) -> String? {
        if from == to { return "Узел нельзя соединить с самим собой." }
        guard nodes.contains(where: { $0.key == from }) else { return "Исходный узел не найден." }
        guard let target = nodes.first(where: { $0.key == to }) else { return "Целевой узел не найден." }
        if target.kind == .trigger { return "В триггер нельзя входить: у него нет входящих связей." }
        if edges.contains(where: { $0.from == from && $0.to == to }) { return "Такая связь уже есть." }
        if reaches(from: to, target: from, edges: edges) {
            return "Получится цикл: узлы уже связаны в обратную сторону."
        }
        return nil
    }

    private static func reaches(from start: String, target: String, edges: [BlueprintEdge]) -> Bool {
        var seen: Set<String> = [start]
        var stack = [start]
        while let current = stack.popLast() {
            for edge in edges where edge.from == current {
                if edge.to == target { return true }
                if seen.insert(edge.to).inserted { stack.append(edge.to) }
            }
        }
        return false
    }

    static func nextKey(existing: Set<String>) -> String {
        var number = existing.count + 1
        var candidate = "node_\(number)"
        while existing.contains(candidate) {
            number += 1
            candidate = "node_\(number)"
        }
        return candidate
    }

    // MARK: Координаты: хранение горизонтальное, показ вертикальный

    /// Позиции узлов хранятся в прежней «горизонтальной» системе: x = уровень
    /// (слева направо), y = ряд внутри уровня. Редактор с 20.12.2026 читается
    /// сверху вниз, как полотно запуска, поэтому оси меняются только при
    /// отрисовке: display.x = stored.y, display.y = stored.x.
    /// Сохранённые координаты не мигрируются: наружу (`onMoveNode`) уходят
    /// обратно в системе хранения через `storedPoint`.
    static func displayPoint(_ stored: CGPoint) -> CGPoint {
        CGPoint(x: stored.y, y: stored.x)
    }

    static func storedPoint(_ display: CGPoint) -> CGPoint {
        CGPoint(x: display.y, y: display.x)
    }

    /// Левый верхний угол графа: 30 по горизонтали, 80 сверху в показе.
    static let origin = storedPoint(CGPoint(x: 30, y: 80))

    /// Раскладка по уровням сверху вниз (DAG): уровень = ряд, соседи внутри
    /// уровня стоят рядом. Шаг считается от реального размера узла, а не от
    /// константы: при крупном Dynamic Type узлы не наезжают друг на друга.
    /// Возвращает координаты хранения, поэтому шаги задаются «наоборот»:
    /// после транспонирования уровни расходятся по высоте узла, соседи — по
    /// ширине.
    static func layout(keys: [String], edges: [CoordinationBoard.Link],
                       nodeSize: CGSize = CGSize(width: nodeWidth, height: nodeHeight)) -> [String: CGPoint] {
        let levels = CoordinationBoard.levels(slots: keys, edges: edges)
        let levelStep = nodeSize.height + nodeGapY // станет шагом вниз
        let rowStep = nodeSize.width + nodeGapX    // станет шагом вбок
        var result: [String: CGPoint] = [:]
        for (levelIndex, level) in levels.enumerated() {
            for (row, key) in level.enumerated() {
                result[key] = CGPoint(x: origin.x + CGFloat(levelIndex) * levelStep,
                                      y: origin.y + CGFloat(row) * rowStep)
            }
        }
        return result
    }

    /// Горизонтальная кривая связи: правая точка узла-источника → левая цель.
    /// Геометрия живёт в общем `WorkflowEdgePath` (`DesignSystem/Graph`).

    private static func nodeJSON(_ node: BlueprintNode) -> JSONValue {
        .object([
            "key": .string(node.key),
            "kind": .string(node.kind.rawValue),
            "title": .string(node.title),
            "config": .object(node.config),
            "output_contract": .object([:]),
        ])
    }

    /// Операции сервера, превращающие current в target (отмена правки,
    /// восстановление исходного графа).
    static func diffOps(from current: BlueprintSnapshot, to target: BlueprintSnapshot) -> [JSONValue] {
        var ops: [JSONValue] = []
        let currentByKey = Dictionary(current.nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let targetByKey = Dictionary(target.nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        for node in target.nodes where currentByKey[node.key] == nil {
            ops.append(.object(["op": .string("add_node"), "node": nodeJSON(node)]))
        }
        for node in target.nodes {
            guard let old = currentByKey[node.key] else { continue }
            if old.title != node.title || old.kind != node.kind || old.config != node.config {
                ops.append(.object([
                    "op": .string("update_node"),
                    "key": .string(node.key),
                    "patch": .object([
                        "kind": .string(node.kind.rawValue),
                        "title": .string(node.title),
                        "config": .object(node.config),
                    ]),
                ]))
            }
        }
        let currentEdges = Set(current.edges.map(\.id))
        let targetEdges = Set(target.edges.map(\.id))
        let targetKeys = Set(target.nodes.map(\.key))
        for edge in current.edges where !targetEdges.contains(edge.id) {
            if targetKeys.contains(edge.from) && targetKeys.contains(edge.to) {
                ops.append(.object([
                    "op": .string("remove_edge"),
                    "from": .string(edge.from),
                    "to": .string(edge.to),
                ]))
            }
        }
        for node in current.nodes where targetByKey[node.key] == nil {
            ops.append(.object(["op": .string("remove_node"), "key": .string(node.key)]))
        }
        for edge in target.edges where !currentEdges.contains(edge.id) {
            ops.append(.object([
                "op": .string("add_edge"),
                "edge": .object([
                    "from": .string(edge.from),
                    "to": .string(edge.to),
                    "when": .string(edge.when),
                ]),
            ]))
        }
        return ops
    }
}

// MARK: - Связи

/// Предпросмотр новой связи, которую тянут от порта: системная пунктирная
/// линия по токенам, без сырого белого.
struct BlueprintConnectPreview: View {
    let start: CGPoint
    let end: CGPoint
    let viewport: CGSize
    let sourceSide: WorkflowPortGeometry.Side

    var body: some View {
        Canvas { context, _ in
            let targetSide: WorkflowPortGeometry.Side = switch sourceSide {
            case .top: .bottom
            case .right: .left
            case .bottom: .top
            case .left: .right
            }
            let path = WorkflowEdgePath.path(from: start, to: end,
                                             sourceSide: sourceSide, targetSide: targetSide)
            context.stroke(path, with: .color(Color.tfText.opacity(0.65)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4]))
        }
        .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

// MARK: - Карточка узла и порты

/// Узел редактора показывает краткое содержание настроек и статус.
struct BlueprintNodeView: View {
    let node: BlueprintNode
    let selected: Bool
    let size: CGSize

    var body: some View {
        WorkflowNodeCard(
            title: node.title,
            kind: node.kind,
            status: node.status,
            mode: .editor,
            detail: node.detail,
            selected: selected,
            size: size
        )
    }
}

struct BlueprintHandleView: View {
    let isSource: Bool
    let label: String
    /// Действие для VoiceOver: порт — единственный жест «протянуть связь»,
    /// который экранный диктор выполнить не может. С действием порт
    /// становится кнопкой с именованным действием «Соединить».
    var action: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.tfSub)
                .frame(width: TFGraph.portDot, height: TFGraph.portDot)
                .overlay { Circle().strokeBorder(Color.tfCard, lineWidth: 2) }
            Color.clear
                .frame(width: TFGraph.hitTarget, height: TFGraph.hitTarget)
                .contentShape(Rectangle())
        }
        .frame(width: TFGraph.hitTarget, height: TFGraph.hitTarget)
        .accessibilityLabel(label)
        .accessibilityAddTraits(action == nil ? AccessibilityTraits() : .isButton)
        .accessibilityActions {
            if let action {
                Button("Соединить", action: action)
            }
        }
    }
}

/// Нативное меню редактирования без переноса карточки в предпросмотр.
private struct NodeSystemEditMenu: UIViewRepresentable {
    struct Action {
        let title: String
        let icon: String
        var attributes: UIMenuElement.Attributes = []
        let perform: () -> Void
    }

    @Binding var isPresented: Bool
    let actions: [Action]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> AnchorView {
        let anchor = AnchorView()
        anchor.isAccessibilityElement = false
        anchor.addInteraction(context.coordinator.interaction)
        return anchor
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        let coordinator = context.coordinator
        coordinator.actions = actions
        coordinator.dismissed = { if isPresented { isPresented = false } }
        guard isPresented else {
            if coordinator.requested {
                coordinator.requested = false
                coordinator.interaction.dismissMenu()
            }
            return
        }
        guard !coordinator.requested else { return }
        coordinator.requested = true
        // Показ после завершения обновления SwiftUI и раскладки якоря.
        Task { @MainActor [weak view, weak coordinator] in
            guard let view, let coordinator, coordinator.requested else { return }
            guard view.window != nil, !view.bounds.isEmpty else {
                coordinator.requested = false
                coordinator.dismissed?()
                return
            }
            coordinator.interaction.presentEditMenu(with: UIEditMenuConfiguration(
                identifier: nil, sourcePoint: CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            ))
        }
    }

    final class AnchorView: UIView {
        // Якорь не забирает тапы, удержание или drag у самого полотна.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency UIEditMenuInteractionDelegate {
        lazy var interaction = UIEditMenuInteraction(delegate: self)
        var actions: [Action] = []
        var dismissed: (() -> Void)?
        var requested = false

        func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                                 menuFor configuration: UIEditMenuConfiguration,
                                 suggestedActions: [UIMenuElement]) -> UIMenu? {
            UIMenu(children: actions.map { item in
                UIAction(title: item.title, image: UIImage(systemName: item.icon), attributes: item.attributes) { _ in
                    item.perform()
                }
            })
        }

        func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                                 targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
            interaction.view?.bounds ?? .null
        }

        func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                                 willPresentMenuFor configuration: UIEditMenuConfiguration,
                                 animator: any UIEditMenuInteractionAnimating) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }

        func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                                 willDismissMenuFor configuration: UIEditMenuConfiguration,
                                 animator: any UIEditMenuInteractionAnimating) {
            requested = false
            dismissed?()
        }
    }
}

// MARK: - Полотно

struct WorkflowBlueprintCanvas: View {
    let nodes: [BlueprintNode]
    let edges: [BlueprintEdge]
    let selectedKey: String
    let editable: Bool
    let focusRequest: BlueprintFocusRequest?
    let onSelect: (String) -> Void
    let onMoveNode: (String, CGPoint) -> Void
    let onConnect: (String, String) -> Void
    /// Открыть инспектор узла из контекстного меню.
    var onInspect: ((String) -> Void)? = nil
    /// Удалить узел из контекстного меню. Триггер не удаляется и не предлагается.
    var onRemoveNode: ((String) -> Void)? = nil
    var onDuplicateNodes: ((Set<String>) async -> String?)? = nil
    /// Короткое сообщение владельцу: почему соединение не удалось.
    var onMessage: ((String) -> Void)? = nil
    var toolsBottomPadding: CGFloat = 16
    var contentTopInset: CGFloat = 0
    var toolsScale: CGFloat = 1
    var extendsGridUnderHeader = false
    /// Запуск процесса: отдельная плашка рядом с масштабом.
    var runActive: Bool = false
    var canStartRun: Bool = false
    var onStartRun: (() -> Void)? = nil
    var onStopRun: (() -> Void)? = nil

    @ScaledMetric(relativeTo: .body) private var nodeWidth: CGFloat = TFGraph.nodeWidth
    @ScaledMetric(relativeTo: .body) private var nodeHeight: CGFloat = TFGraph.editorSize.height
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var previousWidth: CGFloat = 0
    @State private var viewportWasAdjusted = false
    @State private var toolsHeight: CGFloat = 0
    @State private var panStart: CGSize?
    @State private var pinchStart: (zoom: CGFloat, pan: CGSize)?
    @State private var nodeDrag: NodeDrag?
    @GestureState private var trackingNodeDrag = false
    @State private var menuNodeKey: String?
    @State private var markedKeys: Set<String> = []
    @State private var duplicating = false
    @State private var accessibleSource: String?
    @State private var connectDrag: ConnectDrag?
    /// Узел под пальцем во время протягивания связи: подсвечивается зелёным,
    /// если соединить можно, красным — если нельзя.
    @State private var connectTarget: String?
    /// Короткая подсказка на полотне, когда связь не получилась: причина
    /// видна там, где жест, а не только в шторке инспектора.
    @State private var feedback: String?
    @State private var feedbackTask: Task<Void, Never>?

    private struct NodeDrag {
        let key: String
        let origin: CGPoint
        let initialTranslation: CGSize
    }

    /// Одна кнопка запуска: play стартует, квадрат стопа останавливает.
    private var runToggleAction: (() -> Void)? {
        guard let onStartRun, let onStopRun else { return nil }
        return {
            if runActive { onStopRun() } else { onStartRun() }
        }
    }

    // Блок горизонтальный и стоит внизу экрана (решение владельца
    // 20.12.2026): масштаб слева, запуск внутри того же блока.
    private func chromeBar(viewport: CGSize, insets: EdgeInsets) -> some View {
        HStack(spacing: TFSpacing.sm) {
            WorkflowZoomChrome(
                zoom: zoom,
                onZoomOut: { zoomBy(1 / TFGraph.zoomStep, viewport: viewport) },
                onZoomIn: { zoomBy(TFGraph.zoomStep, viewport: viewport) },
                onFit: { fitVisibleGraph(viewport: viewport, insets: insets) },
                axis: .horizontal,
                controlScale: toolsScale,
                maximumSide: max(TFHitTarget.min, (viewport.width - insets.leading - insets.trailing - 2 * TFSpacing.lg - 2)
                                 / (runToggleAction == nil ? 4 : 5)),
                runActive: runActive,
                canStartRun: canStartRun,
                onToggleRun: runToggleAction
            )
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { toolsHeight = $0 }
            Spacer(minLength: 0)
        }
        .padding(.leading, TFSpacing.lg + insets.leading)
        .padding(.bottom, toolsBottomPadding + insets.bottom)
        .frame(width: viewport.width, height: viewport.height, alignment: .bottomLeading)
    }

    private struct ConnectDrag {
        let from: String
        let side: WorkflowPortGeometry.Side
        let point: CGPoint
    }

    private let animated = true

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let world = worldSize(viewport: viewport)
            ZStack(alignment: .topLeading) {
                // Сетка на всё полотно и под движением: точки привязаны к
                // мировым координатам, поэтому панорама и зум двигают их,
                // а край вида остаётся без обрезанного прямоугольника.
                Color.clear
                    .frame(width: viewport.width, height: viewport.height)
                    .contentShape(Rectangle())
                    .gesture(panGesture)
                    .onTapGesture { if !selectedKey.isEmpty { onSelect("") } }
                worldLayer(viewport: viewport, worldSize: world)
                if nodes.isEmpty {
                    TFEmptyState(
                        icon: "point.3.connected.trianglepath.dotted",
                        text: "В графе пока нет узлов",
                        description: "Добавьте этап из стека соединений или начните с пустого графа."
                    )
                    .padding(.horizontal, TFSpacing.screenHorizontal)
                    .frame(width: viewport.width, height: viewport.height)
                    .allowsHitTesting(false)
                }
                if let drag = connectDrag, let from = nodes.first(where: { $0.key == drag.from }) {
                    BlueprintConnectPreview(start: screenPoint(sourcePoint(of: from, side: drag.side)),
                                            end: drag.point, viewport: viewport, sourceSide: drag.side)
                }
                if let feedback {
                    feedbackBanner(feedback, viewport: viewport, bottomInset: proxy.safeAreaInsets.bottom)
                }
                chromeBar(viewport: viewport, insets: proxy.safeAreaInsets)

            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .background {
                if extendsGridUnderHeader {
                    GeometryReader { background in
                        let top = proxy.frame(in: .global).minY - background.frame(in: .global).minY
                        WorkflowGridBackground(scale: zoom, offset: CGSize(width: pan.width, height: pan.height + top),
                                               showsGlow: true)
                    }
                    .ignoresSafeArea(edges: [.top, .bottom])
                } else {
                    WorkflowGridBackground(scale: zoom, offset: pan, showsGlow: true)
                }
            }
            .coordinateSpace(name: "blueprintCanvas")
            .simultaneousGesture(magnifyGesture(viewport: viewport))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Граф, \(WorkflowStatusStyle.nodesText(nodes.count))")
            .accessibilityIdentifier("coord.board")
            .onAppear { applyInitialViewport(size: viewport) }
            .onDisappear { feedbackTask?.cancel() }
            .onChange(of: trackingNodeDrag) { _, tracking in
                if !tracking { nodeDrag = nil }
            }
            .onChange(of: nodes.map(\.key)) { _, keys in
                markedKeys.formIntersection(Set(keys))
                if let key = menuNodeKey, !keys.contains(key) { menuNodeKey = nil }
            }
            .onChange(of: viewport) { _, newValue in applyInitialViewport(size: newValue) }
            .onChange(of: contentTopInset) { oldValue, newValue in
                // Описание и статус приходят после начальной раскладки.
                // Компенсируем их высоту только пока владелец не двигал полотно.
                guard extendsGridUnderHeader, !viewportWasAdjusted, previousWidth > 0 else { return }
                pan.height += newValue - oldValue
            }
            .onChange(of: nodes.isEmpty) { _, isEmpty in if !isEmpty { applyInitialViewport(size: viewport, force: true) } }
            .onChange(of: focusRequest) { _, request in
                guard let request, let node = nodes.first(where: { $0.key == request.key }) else { return }
                let point = BlueprintRules.displayPoint(node.position)
                viewportWasAdjusted = true
                zoom = 1
                pan = CGSize(width: viewport.width / 2 - (point.x + nodeWidth / 2),
                             height: viewport.height / 2 - (point.y + nodeHeight / 2))
            }
        }
    }

    private func worldSize(viewport: CGSize) -> CGSize {
        let shown = nodes.map { BlueprintRules.displayPoint($0.position) }
        let maxX = shown.map { abs($0.x) + nodeWidth }.max() ?? 0
        let maxY = shown.map { abs($0.y) + nodeHeight }.max() ?? 0
        return CGSize(width: max(viewport.width, maxX + 400), height: max(viewport.height, maxY + 400))
    }

    @ViewBuilder
    private func worldLayer(viewport: CGSize, worldSize: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            edgeLayer
            ForEach(nodes) { node in
                nodeLayer(node, viewport: viewport)
            }
        }
        .frame(width: worldSize.width, height: worldSize.height, alignment: .topLeading)
        .scaleEffect(zoom, anchor: .topLeading)
        .offset(x: pan.width, y: pan.height)
    }

    /// Связи редактора: уровни идут сверху вниз, поэтому связь выходит из
    /// НИЖНЕГО порта источника и входит в ВЕРХНИЙ порт цели. Стиль по
    /// состоянию концов, выбранный узел подсвечивает свои связи.
    private var edgeLayer: some View {
        let map = Dictionary(nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let items = edges.compactMap { edge -> WorkflowEdgeLayer.Edge? in
            guard let from = map[edge.from], let to = map[edge.to] else { return nil }
            let style: WorkflowEdgeStyle
            if edge.from == selectedKey || edge.to == selectedKey {
                style = .selected
            } else if from.status == "running" || to.status == "running" {
                style = .active
            } else if from.status == "failed" || to.status == "failed" {
                style = .error
            } else {
                style = .normal
            }
            let fromPoint = BlueprintRules.displayPoint(from.position)
            let toPoint = BlueprintRules.displayPoint(to.position)
            let source = CGRect(origin: fromPoint, size: CGSize(width: nodeWidth, height: nodeHeight))
            let target = CGRect(origin: toPoint, size: CGSize(width: nodeWidth, height: nodeHeight))
            let sides = WorkflowPortGeometry.sides(from: source, to: target)
            return WorkflowEdgeLayer.Edge(
                id: edge.id,
                from: WorkflowPortGeometry.point(on: source, side: sides.0),
                to: WorkflowPortGeometry.point(on: target, side: sides.1),
                style: style, sourceSide: sides.0, targetSide: sides.1,
                label: conditionEdgeLabel(edge, from: from)
            )
        }
        return WorkflowEdgeLayer(edges: items, orientation: .vertical,
                                 animated: animated, paused: false)
    }

    private func conditionEdgeLabel(_ edge: BlueprintEdge, from node: BlueprintNode) -> String? {
        guard node.kind == .condition else { return nil }
        let branch = FactoryConditionPresentation.branch(when: edge.when, artifactKey: edge.artifactKey, config: node.config)
        return branch == .yes || branch == .no ? branch.rawValue : nil
    }

    @ViewBuilder
    private func nodeLayer(_ node: BlueprintNode, viewport: CGSize) -> some View {
        let point = BlueprintRules.displayPoint(node.position)
        let isTarget = connectTarget == node.key
        let targetValid = isTarget && BlueprintRules.canConnect(
            from: connectDrag?.from ?? "", to: node.key, nodes: nodes, edges: edges
        )
        BlueprintNodeView(node: node, selected: selectedKey == node.key || markedKeys.contains(node.key),
                          size: CGSize(width: nodeWidth, height: nodeHeight))
            .overlay {
                if isTarget {
                    RoundedRectangle(cornerRadius: TFGraph.nodeRadius + 4, style: .continuous)
                        .strokeBorder(targetValid ? Color.tfGreen : Color.tfRed, lineWidth: 2)
                        .padding(-4)
                        .allowsHitTesting(false)
                }
            }
            .background {
                if editable, node.kind != .trigger {
                    NodeSystemEditMenu(
                        isPresented: Binding(
                            get: { menuNodeKey == node.key },
                            set: { if !$0, menuNodeKey == node.key { menuNodeKey = nil } }
                        ),
                        actions: nativeNodeActions(node)
                    )
                }
            }
            .position(x: point.x + nodeWidth / 2,
                      y: point.y + nodeHeight / 2)
            .onTapGesture { if menuNodeKey == nil { onSelect(node.key) } }
            .onLongPressGesture(minimumDuration: 0.45, maximumDistance: 8) {
                guard editable, node.kind != .trigger, nodeDrag == nil else { return }
                menuNodeKey = node.key
            }
            .gesture(dragGesture(node, viewport: viewport), isEnabled: editable && menuNodeKey == nil)
            .accessibilityAddTraits(.isButton)
            .accessibilityActions {
                if let onInspect {
                    Button("Открыть настройки узла") { onInspect(node.key) }
                }
                if editable, node.kind != .trigger {
                    Button("Действия узла") { menuNodeKey = node.key }
                }
                if editable, node.kind != .trigger, let onRemoveNode {
                    Button("Удалить узел") { onRemoveNode(node.key) }
                }
            }
            .accessibilityIdentifier("coord.node.\(node.key)")
        let frame = CGRect(origin: point, size: CGSize(width: nodeWidth, height: nodeHeight))
        ForEach(WorkflowPortGeometry.Side.allCases, id: \.self) { side in
            BlueprintHandleView(
                isSource: true,
                label: "Соединить узел \(node.title) с другим",
                action: side == .bottom && editable ? { connectAccessiblePort(node.key) } : nil
            )
            .position(WorkflowPortGeometry.point(on: frame, side: side))
            .allowsHitTesting(editable)
            .accessibilityHidden(side != .bottom)
            .gesture(handleGesture(node, side: side), isEnabled: editable)
        }
    }

    /// VoiceOver соединяет два порта напрямую, без отдельной формы.
    private func connectAccessiblePort(_ key: String) {
        guard let source = accessibleSource else {
            accessibleSource = key
            showFeedback("Выберите порт второго узла.")
            return
        }
        accessibleSource = nil
        if let problem = BlueprintRules.connectProblem(from: source, to: key, nodes: nodes, edges: edges) {
            showFeedback(problem)
        } else {
            onConnect(source, key)
        }
    }

    private func nativeNodeActions(_ node: BlueprintNode) -> [NodeSystemEditMenu.Action] {
        var actions: [NodeSystemEditMenu.Action] = [
            .init(title: markedKeys.contains(node.key) ? "Снять выделение" : "Выделить",
                  icon: "checkmark.circle") {
                if markedKeys.remove(node.key) == nil { markedKeys.insert(node.key) }
            }
        ]
        if let onDuplicateNodes {
            let keys = markedKeys.contains(node.key) ? markedKeys : [node.key]
            actions.append(.init(title: keys.count > 1 ? "Дублировать (\(keys.count))" : "Дублировать",
                                 icon: "plus.square.on.square",
                                 attributes: duplicating ? .disabled : []) {
                duplicating = true
                Task {
                    if let failure = await onDuplicateNodes(keys) { showFeedback(failure) }
                    else { markedKeys.removeAll() }
                    duplicating = false
                }
            })
        }
        if let onRemoveNode {
            actions.append(.init(title: "Удалить", icon: "trash", attributes: .destructive) {
                markedKeys.remove(node.key)
                onRemoveNode(node.key)
            })
        }
        return actions
    }

    /// Короткая подсказка на полотне. Отдельной функцией с явным типом:
    /// в общем ZStack эта цепочка модификаторов упиралась в предел типчекера.
    private func feedbackBanner(_ message: String, viewport: CGSize, bottomInset: CGFloat) -> some View {
        Text(message)
            .tfText(.caption)
            .foregroundStyle(Color.tfText)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, TFSpacing.md)
            .padding(.vertical, TFSpacing.sm)
            .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .strokeBorder(Color.tfStroke, lineWidth: 1)
            }
            .padding(.horizontal, TFSpacing.screenHorizontal)
            .padding(.bottom, toolsBottomPadding + bottomInset + max(toolsHeight, TFHitTarget.min) + TFSpacing.sm)
            .frame(width: viewport.width, height: viewport.height, alignment: .bottom)
            .allowsHitTesting(false)
            .transition(.opacity)
            .onChange(of: message) { _, value in
                AccessibilityNotification.Announcement(value).post()
            }
    }

    private func sourcePoint(of node: BlueprintNode, side: WorkflowPortGeometry.Side) -> CGPoint {
        let point = BlueprintRules.displayPoint(node.position)
        let frame = CGRect(origin: point, size: CGSize(width: nodeWidth, height: nodeHeight))
        return WorkflowPortGeometry.point(on: frame, side: side)
    }

    private func screenPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * zoom + pan.width, y: point.y * zoom + pan.height)
    }

    // MARK: Масштаб и виду «по размеру»

    private func applyInitialViewport(size: CGSize, force: Bool = false) {
        guard !nodes.isEmpty, size.width > 0, size.height > 0 else { return }
        guard force || previousWidth != size.width else { return }
        previousWidth = size.width
        viewportWasAdjusted = false
        // Вертикальная раскладка: «по размеру» — единственный вид, в котором
        // пара соседей гарантированно влезает по ширине на телефоне.
        fitAll(size: size, padding: size.width < 600 ? 0.12 : 0.10, maxZoom: 1)
    }

    /// Правое поле под вертикальный хром: кнопка 44, отступ блока 16 и зазор.
    /// Без него «по размеру» прятало правый столбец узлов под кнопками.
    private var chromeTrailingInset: CGFloat {
        TFGraph.hitTarget + TFSpacing.lg * 2
    }

    private func fitAll(size: CGSize, padding: CGFloat, maxZoom: CGFloat) {
        guard !nodes.isEmpty, size.width > 0, size.height > 0 else { return }
        let shown = nodes.map { BlueprintRules.displayPoint($0.position) }
        let minX = shown.map(\.x).min() ?? 0
        let minY = shown.map(\.y).min() ?? 0
        let maxX = shown.map { $0.x + nodeWidth }.max() ?? nodeWidth
        let maxY = shown.map { $0.y + nodeHeight }.max() ?? nodeHeight
        let contentWidth = max(1, maxX - minX)
        let contentHeight = max(1, maxY - minY)
        let availableWidth = max(1, size.width - size.width * padding * 2 - chromeTrailingInset)
        // По ширине и сверху, а не «весь граф в экран»: на телефоне
        // ужимать до нечитаемых 30% хуже, чем дать прокрутку пальцем.
        let readableFloor: CGFloat = 0.6
        let scale = min(availableWidth / contentWidth, maxZoom)
        let newZoom = min(BlueprintRules.maxZoom, max(readableFloor, scale))
        zoom = newZoom
        let headerInset = extendsGridUnderHeader ? contentTopInset : 0
        pan = CGSize(width: max(TFSpacing.md, (availableWidth - contentWidth * newZoom) / 2) - minX * newZoom,
                     height: headerInset + TFSpacing.md - minY * newZoom)
    }

    private func fitVisibleGraph(viewport: CGSize, insets: EdgeInsets) {
        let bounds = nodes.reduce(CGRect.null) { box, node in
            box.union(CGRect(origin: BlueprintRules.displayPoint(node.position),
                             size: CGSize(width: nodeWidth, height: nodeHeight)))
        }
        let top = max(contentTopInset, insets.top) + TFSpacing.md
        let bottom = insets.bottom + toolsBottomPadding + max(toolsHeight, 48) + TFSpacing.md
        let left = insets.leading + TFSpacing.md
        let right = insets.trailing + TFSpacing.md
        let visible = CGRect(x: left, y: top, width: max(0, viewport.width - left - right),
                             height: max(0, viewport.height - top - bottom))
        guard let fit = BlueprintViewportFit.calculate(graph: bounds, visible: visible) else { return }
        viewportWasAdjusted = true
        zoom = fit.zoom
        pan = fit.pan
    }

    private func zoomBy(_ factor: CGFloat, viewport: CGSize) {
        viewportWasAdjusted = true
        let old = max(zoom, 0.001)
        let next = min(BlueprintRules.maxZoom, max(min(BlueprintRules.minZoom, old), old * factor))
        let center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let ratio = next / old
        pan = CGSize(width: center.x - (center.x - pan.width) * ratio,
                     height: center.y - (center.y - pan.height) * ratio)
        zoom = next
    }

    // MARK: Жесты

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("blueprintCanvas"))
            .onChanged { value in
                guard pinchStart == nil, nodeDrag == nil else { return }
                if panStart == nil {
                    viewportWasAdjusted = true
                    panStart = pan
                }
                let start = panStart ?? pan
                pan = CGSize(width: start.width + value.translation.width,
                             height: start.height + value.translation.height)
            }
            .onEnded { _ in panStart = nil }
    }

    private func magnifyGesture(viewport: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                guard nodeDrag == nil else { return }
                if pinchStart == nil {
                    viewportWasAdjusted = true
                    pinchStart = (zoom: zoom, pan: pan)
                }
                guard let start = pinchStart else { return }
                let newZoom = min(BlueprintRules.maxZoom, max(min(BlueprintRules.minZoom, start.zoom), start.zoom * value.magnification))
                let anchor = CGPoint(x: value.startAnchor.x * viewport.width,
                                     y: value.startAnchor.y * viewport.height)
                let ratio = newZoom / max(start.zoom, 0.001)
                pan = CGSize(width: anchor.x - (anchor.x - start.pan.width) * ratio,
                             height: anchor.y - (anchor.y - start.pan.height) * ratio)
                zoom = newZoom
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func dragGesture(_ node: BlueprintNode, viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .named("blueprintCanvas"))
            .updating($trackingNodeDrag) { _, tracking, _ in tracking = true }
            .onChanged { value in
                guard menuNodeKey == nil else { return }
                let shownOrigin = BlueprintRules.displayPoint(node.position)
                if nodeDrag == nil || nodeDrag?.key != node.key {
                    viewportWasAdjusted = true
                    nodeDrag = NodeDrag(key: node.key, origin: shownOrigin, initialTranslation: value.translation)
                    return
                }
                guard let drag = nodeDrag, drag.key == node.key else { return }
                let safeZoom = max(zoom, 0.001)
                var next = CGPoint(
                    x: drag.origin.x + (value.translation.width - drag.initialTranslation.width) / safeZoom,
                    y: drag.origin.y + (value.translation.height - drag.initialTranslation.height) / safeZoom
                )
                let inset: CGFloat = 4
                let minX = (inset - pan.width) / safeZoom
                let minY = (inset - pan.height) / safeZoom
                let maxX = (viewport.width - inset - pan.width) / safeZoom - nodeWidth
                let maxY = (viewport.height - inset - pan.height) / safeZoom - nodeHeight
                next.x = max(minX, min(next.x, max(minX, maxX)))
                next.y = max(minY, min(next.y, max(minY, maxY)))
                // Наружу — в системе хранения: редактор не мигрирует координаты.
                onMoveNode(node.key, BlueprintRules.storedPoint(next))
            }
            .onEnded { _ in nodeDrag = nil }
    }

    /// Узел под точкой жеста (в мировых координатах). Порог тот же, что был
    /// у попадания при отпускании, плюс запас вокруг узла.
    private func hoveredTarget(_ location: CGPoint, from source: String) -> String? {
        let worldX = (location.x - pan.width) / max(zoom, 0.001)
        let worldY = (location.y - pan.height) / max(zoom, 0.001)
        return nodes.first { target in
            let point = BlueprintRules.displayPoint(target.position)
            return target.key != source && CGRect(
                x: point.x - 12, y: point.y - 12,
                width: nodeWidth + 24, height: nodeHeight + 24
            ).contains(CGPoint(x: worldX, y: worldY))
        }?.key
    }

    private func handleGesture(_ node: BlueprintNode, side: WorkflowPortGeometry.Side) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("blueprintCanvas"))
            .onChanged { value in
                feedbackTask?.cancel()
                feedback = nil
                connectDrag = ConnectDrag(from: node.key, side: side, point: value.location)
                connectTarget = hoveredTarget(value.location, from: node.key)
            }
            .onEnded { value in
                let target = hoveredTarget(value.location, from: node.key)
                defer {
                    connectDrag = nil
                    connectTarget = nil
                }
                guard let target else {
                    // Молчание только при случайном тапе: если связь реально
                    // тянули и бросили в пустоте, объясняем, что делать.
                    if abs(value.translation.width) + abs(value.translation.height) > 12 {
                        showFeedback("Отпустите связь на другом узле.")
                    }
                    return
                }
                if let problem = BlueprintRules.connectProblem(
                    from: node.key, to: target, nodes: nodes, edges: edges
                ) {
                    showFeedback(problem)
                } else {
                    onConnect(node.key, target)
                }
            }
    }

    /// Подсказка на полотне на несколько секунд: экранный диктор читает её
    /// сразу (живой регион), зрячий владелец видит причину у места жеста.
    private func showFeedback(_ text: String) {
        onMessage?(text)
        feedback = text
        feedbackTask?.cancel()
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            feedback = nil
        }
    }
}

// MARK: - Группы видов для стека соединений

enum BlueprintKindGroup: String, CaseIterable, Identifiable {
    case launch, data, execute, logic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launch: "Запуск"
        case .data: "Данные"
        case .execute: "Действия"
        case .logic: "Логика"
        }
    }

    var symbol: String {
        switch self {
        case .launch: "bolt.fill"
        case .data: "doc.text.magnifyingglass"
        case .execute: "person.crop.circle"
        case .logic: "arrow.triangle.branch"
        }
    }

    var kinds: [FactoryNodeKind] {
        switch self {
        case .launch: [.trigger]
        case .data: [.context, .text, .attachment]
        case .execute: [.script, .skill, .worker]
        case .logic: [.condition, .wait, .merge, .loop]
        }
    }
}

// MARK: - Стек соединений (боковая панель)

struct BlueprintStackPanel: View {
    let editable: Bool
    let busy: Bool
    let onAdd: (FactoryNodeKind) -> Void
    @State private var expanded: Set<BlueprintKindGroup> = [.launch]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Стек соединений")
                    .tfText(.action)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tfText)
                Spacer(minLength: 0)
                Image(systemName: "square.split.1x2")
                    .tfTypeFont(size: 15, weight: .regular)
                    .foregroundStyle(Color.tfSub)
            }
            Text("Выберите действие, чтобы добавить его после выбранного узла.")
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
                .padding(.top, 8)
                .padding(.bottom, 12)
            ForEach(BlueprintKindGroup.allCases) { group in
                groupCard(group)
                    .padding(.top, 9)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfCard.opacity(0.96), in: Rectangle())
    }

    private func groupCard(_ group: BlueprintKindGroup) -> some View {
        VStack(spacing: 0) {
            Button { toggle(group) } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.tfStroke.opacity(0.65), lineWidth: 1)
                        Image(systemName: group.symbol)
                            .tfTypeFont(size: 12, weight: .semibold)
                            .foregroundStyle(Color.tfSub)
                    }
                    .frame(width: 27, height: 27)
                    Text(group.title)
                        .tfText(.meta)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.tfText)
                    Text("\(group.kinds.count)")
                        .tfText(.caption)
                        .monospaced()
                        .foregroundStyle(Color.tfSub)
                    Spacer(minLength: 0)
                    Text(expanded.contains(group) ? "−" : "+")
                        .tfText(.action)
                        .foregroundStyle(Color.tfSub)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("blueprint.group.\(group.rawValue)")
            if expanded.contains(group) {
                Rectangle().fill(Color.tfStroke.opacity(0.55)).frame(height: 1)
                VStack(spacing: 0) {
                    ForEach(group.kinds, id: \.self) { kind in
                        actionButton(kind)
                    }
                }
                .padding(6)
            }
        }
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.tfStroke.opacity(0.55), lineWidth: 1)
        }
    }

    private func actionButton(_ kind: FactoryNodeKind) -> some View {
        Button { onAdd(kind) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                    Text(kind.rawValue)
                        .textCase(.uppercase)
                        .tfText(.caption)
                        .monospaced()
                        .tracking(0.6)
                        .foregroundStyle(Color.tfSub)
                }
                Spacer(minLength: 0)
                Text("+")
                    .tfText(.title)
                    .fontWeight(.regular)
                    .foregroundStyle(Color.tfSub)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!editable || busy)
        .opacity(editable ? 1 : 0.45)
        .accessibilityIdentifier("blueprint.add.\(kind.rawValue)")
    }

    private func toggle(_ group: BlueprintKindGroup) {
        if expanded.contains(group) {
            expanded.remove(group)
        } else {
            expanded.insert(group)
        }
    }
}

// MARK: - Форма редактирования шага

struct BlueprintEditForm: View {
    @Binding var editing: BlueprintEditing
    let busy: Bool
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        Section("Название узла") {
            TextField("Например: Проверить отчёт", text: $editing.title)
                .tfText(.body)
                .accessibilityIdentifier("blueprint.edit.title")
        }
        Section("Вид") {
            Picker("Вид", selection: $editing.kind) {
                ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                    Label(candidate.title, systemImage: candidate.symbol).tag(candidate)
                }
            }
            .accessibilityIdentifier("blueprint.edit.kind")
            Text(editing.kind.nodeDescription)
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        Section("Параметры") {
            FactoryConfigFields(config: Binding(
                get: { editing.config },
                set: { editing.config = $0 }
            ), nodeKey: editing.key, kind: editing.kind)
        }
        Section {
            Button("Сохранить узел", action: onSave)
                .disabled(busy)
                .accessibilityIdentifier("blueprint.edit.save")
            Button("Отмена", role: .cancel, action: onCancel)
                .accessibilityIdentifier("blueprint.edit.cancel")
        }
    }
}

// MARK: - Панель редактирования под полотном

struct BlueprintEditorPanel: View {
    let nodes: [BlueprintNode]
    let edges: [BlueprintEdge]
    let selectedNode: BlueprintNode?
    let editable: Bool
    let busy: Bool
    let message: String
    let canUndo: Bool
    let canReset: Bool
    @Binding var editing: BlueprintEditing?
    let onFocus: (String) -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onSave: () -> Void
    let onCancelEdit: () -> Void
    let onUndo: () -> Void
    let onReset: () -> Void

    var body: some View {
        Group {
            if editable {
                Section("Выбранный узел") {
                    Picker("Узел", selection: Binding(
                        get: { selectedNode?.key ?? "" },
                        set: { onFocus($0) }
                    )) {
                        Text("Новый узел без связей").tag("")
                        ForEach(nodes) { node in
                            Text(node.title).tag(node.key)
                        }
                    }
                    .accessibilityIdentifier("blueprint.selected.pick")
                    Text("Новый узел встанет после выбранного; «Новый узел без связей» ставит его отдельно.")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfDim)
                }
                Section {
                    Button("Изменить узел", action: onEdit)
                        .disabled(selectedNode == nil || busy)
                        .accessibilityIdentifier("blueprint.edit.open")
                    Button("Удалить выбранный узел", role: .destructive, action: onRemove)
                        .disabled(selectedNode == nil || busy || selectedNode?.kind == .trigger)
                        .accessibilityIdentifier("blueprint.remove")
                    if selectedNode?.kind == .trigger {
                        Text("Триггер нельзя удалить: это точка входа графа.")
                            .tfText(.caption)
                            .foregroundStyle(Color.tfDim)
                    }
                }
                if editing != nil {
                    BlueprintEditForm(
                        editing: Binding(
                            get: { editing ?? BlueprintEditing(key: "", title: "", kind: .worker, config: [:]) },
                            set: { editing = $0 }
                        ),
                        busy: busy, onSave: onSave, onCancel: onCancelEdit
                    )
                }
            } else {
                readOnlyNotice
            }
            Section {
                Text(message)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("blueprint.message")
                Button("Отменить последнее изменение", action: onUndo)
                    .disabled(!editable || busy || !canUndo)
                    .accessibilityIdentifier("blueprint.undo")
                Button("Восстановить исходный рабочий процесс", action: onReset)
                    .disabled(!editable || busy || !canReset)
                    .accessibilityIdentifier("blueprint.reset")
            }
        }
    }

    private var readOnlyNotice: some View {
        Section("Только просмотр") {
            if let selectedNode {
                LabeledContent("Узел", value: selectedNode.title)
                LabeledContent("Вид", value: selectedNode.kind.title)
                LabeledContent("Статус") {
                    Text(WorkflowStatusStyle(selectedNode.status).label)
                        .tfText(.meta)
                        .foregroundStyle(WorkflowStatusStyle(selectedNode.status).tint)
                }
                if !selectedNode.detail.isEmpty {
                    Text(selectedNode.detail)
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Правка недоступна во время запуска или без прав владельца.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }
}

// MARK: - Экран конструктора

struct WorkflowBlueprintEditor: View {
    let taskID: String
    let model: PlanWindowModel
    let editable: Bool

    @Environment(SessionStore.self) private var session

    @State private var nodes: [BlueprintNode] = []
    @State private var edges: [BlueprintEdge] = []
    @State private var positions: [String: CGPoint] = [:]
    @State private var selectedKey = ""
    /// Последний тап по узлу: первый тап выбирает, второй по тому же узлу
    /// открывает инспектор. Отдельно от `selectedKey`, потому что узел может
    /// быть выбран и без тапа (первый узел после синхронизации).
    @State private var lastTappedKey = ""
    @State private var editing: BlueprintEditing?
    @State private var message = "Выберите действие справа или перетащите узел, чтобы начать."
    @State private var history: [BlueprintSnapshot] = []
    @State private var initialSnapshot: BlueprintSnapshot?
    @State private var syncedFingerprint = ""
    @State private var templateSlug: String?
    @State private var busy = false
    @State private var width: CGFloat = 0
    @State private var focusRequest: BlueprintFocusRequest?
    @State private var focusToken = 0
    @State private var showImport = false
    @State private var inspectorPresented = false
    @State private var showAdd = false
    @State private var creatingBlank = false
    @State private var confirmBlank = false

    /// Тот же масштабируемый размер, что рисует полотно: от него считаются
    /// раскладка и проверка свободного места при вставке.
    @ScaledMetric(relativeTo: .body) private var nodeWidth: CGFloat = TFGraph.nodeWidth
    @ScaledMetric(relativeTo: .body) private var nodeHeight: CGFloat = TFGraph.editorSize.height

    /// Шаги в системе хранения: полотно читается сверху вниз, поэтому
    /// следующий уровень уходит по stored.x, а сосед по уровню — по stored.y.
    private var stepLevel: CGFloat { nodeHeight + BlueprintRules.nodeGapY }
    private var stepSibling: CGFloat { nodeWidth + BlueprintRules.nodeGapX }

    private var isOwner: Bool { session.currentUser?.role == .owner }

    private var serverFingerprint: String {
        let slug = model.factory.chosenTemplate ?? ""
        let version = model.factory.template?.version ?? 0
        let nodesPart = model.canvasNodes.map { "\($0.key)|\($0.title)|\($0.kind?.rawValue ?? "")|\($0.status)" }.joined(separator: ",")
        let edgesPart = model.canvasEdgeDefs.map { "\($0.from)>\($0.to):\($0.when):\($0.artifactKey ?? "")" }.joined(separator: ",")
        return "\(slug)#\(version)#\(nodesPart)#\(edgesPart)"
    }

    private var selectedNode: BlueprintNode? {
        nodes.first(where: { $0.key == selectedKey })
    }

    private var blueprintTitle: String {
        let name = model.factory.currentTemplateName
        return name.isEmpty || name == "Шаблон" ? "Рабочий процесс" : name
    }

    /// Экспорт тем же контрактом, что принимает импорт: slug/name/nodes/edges.
    /// Координаты полотна в схему не входят, поэтому выгруженное читается
    /// обратно без потерь по составу графа.
    private var exportText: String {
        FactoryTemplateExport(
            slug: templateSlug ?? model.factory.chosenTemplate ?? "workflow-export",
            name: blueprintTitle,
            finishPolicy: model.factory.template?.finishPolicy ?? "auto",
            nodes: nodes.map {
                ApiFactoryNodeDef(
                    key: $0.key,
                    kind: $0.kind,
                    title: $0.title,
                    config: .object($0.config),
                    outputContract: .object([:])
                )
            },
            edges: edges.map {
                ApiFactoryEdgeDef(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
            }
        ).text()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            chromeRow
            if width >= 1050 {
                HStack(alignment: .top, spacing: 0) {
                    canvasColumn
                    BlueprintStackPanel(editable: editable, busy: busy, onAdd: { kind in
                        Task { await addNode(kind: kind, editNow: false) }
                    })
                    .frame(width: 254)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.tfStroke.opacity(0.5)).frame(width: 1)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    canvasColumn
                    BlueprintStackPanel(editable: editable, busy: busy, onAdd: { kind in
                        Task { await addNode(kind: kind, editNow: false) }
                    })
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.tfStroke.opacity(0.5)).frame(height: 1)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task { sync(force: true) }
        .onChange(of: serverFingerprint) { _, _ in sync() }
        .tfSheet(isPresented: $showImport) {
            FactoryImportSheet { text in
                await model.factory.importSchema(text, taskID: taskID)
            }
        }
        .tfSheet(isPresented: $showAdd) {
            addStageSheet
        }
        .tfSheet(isPresented: $inspectorPresented) {
            inspector
        }
        .confirmationDialog("Создать пустой граф?", isPresented: $confirmBlank, titleVisibility: .visible) {
            Button("Создать") { Task { await createBlank() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Текущий граф заменится новым шаблоном с одним узлом «Триггер».")
        }
        // Системная «⋯» в правом верхнем углу, как в остальном приложении:
        // шаблон и функции схемы живут там, а не отдельной группой на полотне.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if isOwner {
                        Section("Шаблон") {
                            ForEach(model.factory.publishedTemplates) { template in
                                Button("\(template.name) · v\(template.version)") {
                                    Task { await model.factory.chooseTemplate(template.slug) }
                                }
                                .disabled(model.factory.runActive)
                            }
                        }
                        Divider()
                        Button("Импорт схемы", systemImage: "square.and.arrow.down") { showImport = true }
                            .disabled(creatingBlank || model.factory.runActive)
                        Button("Создать пустой граф", systemImage: "rectangle.dashed") {
                            if nodes.isEmpty { Task { await createBlank() } } else { confirmBlank = true }
                        }
                        .disabled(creatingBlank || model.factory.runActive)
                        if !exportText.isEmpty {
                            ShareLink(item: exportText, preview: SharePreview(blueprintTitle)) {
                                Label("Экспорт схемы", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .accessibilityLabel("Ещё")
                .accessibilityHint("Шаблон, импорт, пустой граф, экспорт")
                .accessibilityIdentifier("graph.more")
            }
        }
    }

    private var addStageSheet: some View {
        let preset = CoordinationBoard.atEnd(
            slots: nodes.map(\.key),
            edges: edges.map { CoordinationBoard.Link(from: $0.from, to: $0.to) }
        )
        let titles = Dictionary(nodes.map { ($0.key, $0.title) }, uniquingKeysWith: { first, _ in first })
        return FactoryAddNodeSheet(
            preset: preset,
            existingKeys: Set(nodes.map(\.key)),
            afterTitles: preset.after.map { titles[$0] ?? $0 },
            beforeTitles: preset.before.map { titles[$0] ?? $0 },
            onSave: { key, title, kind, config in
                await addNode(kind: kind, key: key, title: title, config: config)
            }
        )
    }

    // MARK: Шапка

    private var header: some View {
        Group {
            if width > 0 && width < 480 {
                VStack(alignment: .leading, spacing: 12) {
                    headerHeading
                }
            } else {
                HStack(spacing: 12) {
                    headerHeading
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Color.tfCard, in: Rectangle())
    }

    private var headerHeading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(blueprintTitle)
                .tfText(.title)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
            Text("КОНСТРУКТОР ПОЛОТНА")
                .tfText(.caption)
                .monospaced()
                .tracking(1.4)
                .foregroundStyle(Color.tfSub)
                .lineLimit(1)
        }
    }

    /// Строка выбора шаблона и решений по запуску. Селектор шаблона живёт
    /// своей группой и никогда не смешивается с действиями; решения по
    /// запуску — отдельная группа. Запуск и остановка живут ровно в одном
    /// месте — в хроме полотна справа.
    private var chromeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: TFSpacing.sm) {
                if isOwner, let run = model.factory.detail?.run, run.status == "waiting_owner" {
                    WorkflowChromeGroup {
                        HStack(spacing: 0) {
                            WorkflowChromeSegment(title: "Отклонить", identifier: "factory.run.reject") {
                                Task { await model.factory.decide(run, approve: false, taskID: taskID) }
                            }
                            WorkflowChromeDivider(axis: .horizontal)
                            WorkflowChromeSegment(title: "Одобрить", identifier: "factory.run.approve",
                                                  prominent: true, tint: Color.tfGreen) {
                                Task { await model.factory.decide(run, approve: true, taskID: taskID) }
                            }
                        }
                    }
                    .fixedSize()
                }
                if let status = model.factory.detail?.run.status {
                    Text(factoryRunStatusTitle(status))
                        .tfText(.caption)
                        .foregroundStyle(WorkflowStatusStyle(status).tint)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color.tfCard, in: Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.tfStroke.opacity(0.5)).frame(height: 1)
        }
    }

    // MARK: Колонка полотна

    private var canvasHeight: CGFloat {
        if width > 0 && width < 480 { return 360 }
        if width >= 1050 { return 460 }
        return 410
    }

    private var canvasColumn: some View {
        VStack(spacing: 0) {
            WorkflowBlueprintCanvas(
                nodes: nodes,
                edges: edges,
                selectedKey: selectedKey,
                editable: editable,
                focusRequest: focusRequest,
                onSelect: { key in
                    lastTappedKey = key
                    selectedKey = key
                    editing = nil
                    inspectorPresented = !key.isEmpty
                },
                onMoveNode: { key, position in
                    guard editable else { return }
                    if let index = nodes.firstIndex(where: { $0.key == key }) {
                        nodes[index].position = position
                        positions[key] = position
                    }
                },
                onConnect: { from, to in
                    Task { await connect(from: from, to: to) }
                },
                onInspect: { key in
                    selectedKey = key
                    lastTappedKey = key
                    inspectorPresented = true
                },
                onRemoveNode: { key in
                    Task { await removeNode(key: key) }
                },
                onDuplicateNodes: { keys in
                    guard editable, !busy else { return "Граф сейчас недоступен для правки." }
                    busy = true
                    defer { busy = false }
                    let result = await model.factory.duplicateNodes(keys, taskID: taskID)
                    if result.error == nil { sync(force: true) }
                    return result.error
                },
                onMessage: { text in message = text },
                runActive: model.factory.runActive,
                canStartRun: isOwner && !model.factory.runActive && model.factory.template != nil,
                onStartRun: isOwner ? { startRun() } : nil,
                onStopRun: isOwner ? { stopRun() } : nil
            )
            // Долгое нажатие на пустом месте: только добавление этапа
            // (решение владельца 20.12.2026).
            .contextMenu {
                if editable {
                    Button { showAdd = true } label: {
                        Label("Добавить этап", systemImage: "plus.rectangle.on.rectangle")
                    }
                }
            }
            .frame(height: canvasHeight)

            statusBar
        }
    }

    /// Две явные команды вместо переключателя: подтверждение «стоп» не должно
    /// запустить новый процесс, если старый завершился, пока владелец читал
    /// вопрос.
    private func startRun() {
        Task { await model.factory.start(taskID: taskID) }
    }

    private func stopRun() {
        guard let run = model.factory.detail?.run else { return }
        Task { await model.factory.cancelRun(run, taskID: taskID) }
    }

    /// Инспектор узла — снизу, на системной шторке: детали и инструмент
    /// больше не занимают место под полотном (решение владельца 20.12.2026).
    private var inspector: some View {
        WorkflowInspectorSheet(
            title: selectedNode?.title ?? "Новый узел",
            kind: selectedNode?.kind,
            status: selectedNode?.status,
            detail: selectedNode?.detail,
            tool: selectedNode?.tool
        ) {
            BlueprintEditorPanel(
                nodes: nodes,
                edges: edges,
                selectedNode: selectedNode,
                editable: editable,
                busy: busy,
                message: message,
                canUndo: !history.isEmpty,
                canReset: initialSnapshot != nil,
                editing: $editing,
                onFocus: { key in focusNode(key) },
                onEdit: { openEditor() },
                onRemove: { Task { await removeSelected() } },
                onSave: { Task { await saveEditing() } },
                onCancelEdit: { editing = nil },
                onUndo: { Task { await undo() } },
                onReset: { Task { await restoreInitial() } }
            )
        }
    }

    /// Низ полотна: размер графа и вход в инспектор выбранного узла.
    /// Кнопок правки здесь нет: действия живут в шапке и в хроме полотна.
    private var statusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle().fill(Color.tfSub).frame(width: 6, height: 6)
                Text("\(WorkflowStatusStyle.nodesText(nodes.count)) · \(WorkflowStatusStyle.edgesText(edges.count)) · \(nodes.count) из \(BlueprintRules.maxNodes)")
                    .tfText(.caption)
                    .monospaced()
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("В графе \(WorkflowStatusStyle.nodesText(nodes.count)) и \(WorkflowStatusStyle.edgesText(edges.count)), лимит \(BlueprintRules.maxNodes)")
            Spacer(minLength: 0)
            if !selectedKey.isEmpty {
                WorkflowChromeGroup {
                    WorkflowChromeSegment(title: "Настройки узла", symbol: "info.circle",
                                          identifier: "blueprint.inspector.open") {
                        inspectorPresented = true
                    }
                }
                .fixedSize()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.tfCard, in: Rectangle())
        .overlay(alignment: .top) {
            Rectangle().fill(Color.tfStroke.opacity(0.5)).frame(height: 1)
        }
    }

    // MARK: Синхронизация с сервером

    private func sync(force: Bool = false) {
        let fingerprint = serverFingerprint
        guard force || fingerprint != syncedFingerprint else { return }
        let slug = model.factory.chosenTemplate
        if slug != templateSlug {
            templateSlug = slug
            positions = [:]
            history = []
            initialSnapshot = nil
            selectedKey = ""
            lastTappedKey = ""
            editing = nil
            focusRequest = nil
        }
        let incoming = model.canvasNodes
        let links = model.canvasEdges
        let layout = BlueprintRules.layout(
            keys: incoming.map(\.key), edges: links,
            nodeSize: CGSize(width: nodeWidth, height: nodeHeight)
        )
        var nextNodes: [BlueprintNode] = []
        for item in incoming {
            let definition = model.nodeDef(for: item.key)
            let kind = definition?.kind ?? item.kind ?? .worker
            let config = definition?.config ?? [:]
            let position = positions[item.key] ?? layout[item.key] ?? BlueprintRules.origin
            positions[item.key] = position
            nextNodes.append(BlueprintNode(key: item.key, title: item.title, kind: kind,
                                           config: config, position: position, status: item.status))
        }
        let nextEdges = model.canvasEdgeDefs.map {
            BlueprintEdge(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
        }
        nodes = nextNodes
        edges = nextEdges
        if initialSnapshot == nil {
            initialSnapshot = BlueprintSnapshot(nodes: nextNodes, edges: nextEdges)
            if selectedKey.isEmpty, let first = nextNodes.first { selectedKey = first.key }
        }
        if let key = editing?.key, !nextNodes.contains(where: { $0.key == key }) { editing = nil }
        syncedFingerprint = fingerprint
    }

    // MARK: Операции с графом

    private static func addEdgeOp(from: String, to: String) -> JSONValue {
        FactoryEdgeOps.add(from: from, to: to)
    }

    private static func removeEdgeOp(from: String, to: String) -> JSONValue {
        FactoryEdgeOps.remove(from: from, to: to)
    }

    @discardableResult
    private func commit(_ ops: [JSONValue], success message: String, positionsOverride: [String: CGPoint]? = nil) async -> Bool {
        guard editable, !busy, !ops.isEmpty else { return false }
        let before = BlueprintSnapshot(nodes: nodes, edges: edges)
        let savedPositions = positions
        busy = true
        if let positionsOverride { positions = positionsOverride }
        let failure = await model.factory.applyOps(ops, taskID: taskID)
        busy = false
        if let failure {
            positions = savedPositions
            self.message = failure
            return false
        }
        history.append(before)
        self.message = message
        sync(force: true)
        return true
    }

    /// Добавить узел. Из панели добавления приходят готовые ключ, название и
    /// конфиг; из бокового списка видов — только вид, остальное по умолчанию.
    @discardableResult
    private func addNode(kind: FactoryNodeKind, editNow: Bool = false,
                         key requestedKey: String? = nil,
                         title requestedTitle: String? = nil,
                         config: [String: JSONValue] = [:]) async -> String? {
        guard editable, !busy else { return "Правка недоступна во время запуска или без прав владельца" }
        if nodes.count >= BlueprintRules.maxNodes {
            message = "Полотно поддерживает до \(BlueprintRules.maxNodes) узлов. Удалите узел, чтобы добавить новый."
            return message
        }
        let selected = selectedNode
        let key = requestedKey ?? BlueprintRules.nextKey(existing: Set(nodes.map(\.key)))
        guard !nodes.contains(where: { $0.key == key }) else {
            message = "Узел с ключом \(key) уже есть."
            return message
        }
        let label = requestedTitle ?? kind.title
        // Новый узел встаёт на уровень ниже выбранного (stored.x), а при
        // занятом месте сдвигается вбок к соседям (stored.y).
        var position = selected.map {
            CGPoint(x: $0.position.x + stepLevel, y: $0.position.y)
        } ?? BlueprintRules.origin
        while nodes.contains(where: {
            abs($0.position.x - position.x) < stepLevel && abs($0.position.y - position.y) < stepSibling
        }) {
            position.y += stepSibling
        }
        var ops: [JSONValue] = [.object([
            "op": .string("add_node"),
            "node": .object([
                "key": .string(key),
                "kind": .string(kind.rawValue),
                "title": .string(label),
                "config": .object(config),
                "output_contract": .object([:]),
            ]),
        ])]
        var placement = ""
        if let selected {
            if kind == .trigger {
                placement = " (без входящей связи)"
            } else {
                ops.append(Self.addEdgeOp(from: selected.key, to: key))
                let outgoing = edges.filter { $0.from == selected.key }
                if outgoing.count == 1, outgoing[0].to != key {
                    let successor = outgoing[0]
                    ops.append(Self.addEdgeOp(from: key, to: successor.to))
                    ops.append(Self.removeEdgeOp(from: selected.key, to: successor.to))
                }
                placement = " после \(selected.title)"
            }
        }
        let newPositions = positions.merging([key: position]) { _, new in new }
        let ok = await commit(ops, success: "\(label) добавлен\(placement).", positionsOverride: newPositions)
        if ok {
            selectedKey = key
            if editNow {
                editing = BlueprintEditing(key: key, title: label, kind: kind, config: config)
            }
        }
        return ok ? nil : message
    }

    /// Новый пустой граф: создаём и сразу синхронизируем полотно.
    private func createBlank() async {
        guard !creatingBlank else { return }
        creatingBlank = true
        defer { creatingBlank = false }
        selectedKey = ""
        lastTappedKey = ""
        editing = nil
        _ = await model.factory.createBlankGraph(taskID: taskID)
        sync(force: true)
    }

    private func openEditor() {
        guard let node = selectedNode, editable else { return }
        editing = BlueprintEditing(key: node.key, title: node.title, kind: node.kind, config: node.config)
        message = "Редактирование шага \(node.title)."
    }

    private func saveEditing() async {
        guard let editing, editable, !busy else { return }
        let title = editing.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            message = "Название шага не может быть пустым."
            return
        }
        guard let current = nodes.first(where: { $0.key == editing.key }) else {
            self.editing = nil
            return
        }
        if current.title == title && current.kind == editing.kind && current.config == editing.config {
            self.editing = nil
            return
        }
        let ops: [JSONValue] = [.object([
            "op": .string("update_node"),
            "key": .string(editing.key),
            "patch": .object([
                "kind": .string(editing.kind.rawValue),
                "title": .string(title),
                "config": .object(editing.config),
            ]),
        ])]
        let ok = await commit(ops, success: "\(title) обновлён.")
        if ok { self.editing = nil }
    }

    private func removeSelected() async {
        guard let key = selectedNode?.key else { return }
        await removeNode(key: key)
    }

    private func removeNode(key: String) async {
        guard editable, !busy, let node = nodes.first(where: { $0.key == key }) else { return }
        guard node.kind != .trigger else {
            message = "Триггер удалить нельзя: это точка входа графа."
            return
        }
        let incoming = edges.filter { $0.to == node.key }
        let outgoing = edges.filter { $0.from == node.key }
        var ops: [JSONValue] = [.object(["op": .string("remove_node"), "key": .string(node.key)])]
        let remainingNodes = nodes.filter { $0.key != node.key }
        let remainingEdges = edges.filter { $0.from != node.key && $0.to != node.key }
        var bridged = false
        if incoming.count == 1, outgoing.count == 1 {
            let from = incoming[0].from
            let to = outgoing[0].to
            if BlueprintRules.canConnect(from: from, to: to, nodes: remainingNodes, edges: remainingEdges) {
                ops.append(Self.addEdgeOp(from: from, to: to))
                bridged = true
            }
        }
        var newPositions = positions
        newPositions[node.key] = nil
        let ok = await commit(
            ops,
            success: bridged
                ? "\(node.title) удалён. Соседние шаги остались соединены."
                : "\(node.title) и его связи удалены.",
            positionsOverride: newPositions
        )
        if ok {
            selectedKey = ""
            lastTappedKey = ""
            editing = nil
            if nodes.isEmpty { inspectorPresented = false }
        }
    }

    private func connect(from: String, to: String) async {
        guard editable, !busy else { return }
        if let problem = BlueprintRules.connectProblem(from: from, to: to, nodes: nodes, edges: edges) {
            message = problem
            return
        }
        _ = await commit([Self.addEdgeOp(from: from, to: to)], success: "Связь добавлена.")
    }

    private func undo() async {
        guard editable, !busy, let previous = history.last else { return }
        let current = BlueprintSnapshot(nodes: nodes, edges: edges)
        let ops = BlueprintRules.diffOps(from: current, to: previous)
        guard !ops.isEmpty else {
            history.removeLast()
            return
        }
        let savedPositions = positions
        let previousPositions = Dictionary(previous.nodes.map { ($0.key, $0.position) }, uniquingKeysWith: { first, _ in first })
        let before = current
        busy = true
        positions = previousPositions
        let failure = await model.factory.applyOps(ops, taskID: taskID)
        busy = false
        if let failure {
            positions = savedPositions
            message = failure
            return
        }
        history.removeLast()
        let lastNode = previous.nodes.first
        if editing != nil { editing = nil }
        sync(force: true)
        _ = before
        if selectedKey.isEmpty, let lastNode { selectedKey = lastNode.key }
        message = "Последнее изменение отменено."
    }

    private func restoreInitial() async {
        guard editable, !busy, let initial = initialSnapshot else { return }
        let current = BlueprintSnapshot(nodes: nodes, edges: edges)
        guard current != initial else {
            message = "Граф уже исходный."
            return
        }
        let ops = BlueprintRules.diffOps(from: current, to: initial)
        guard !ops.isEmpty else { return }
        let savedPositions = positions
        let initialPositions = Dictionary(initial.nodes.map { ($0.key, $0.position) }, uniquingKeysWith: { first, _ in first })
        busy = true
        positions = initialPositions
        let failure = await model.factory.applyOps(ops, taskID: taskID)
        busy = false
        if let failure {
            positions = savedPositions
            message = failure
            return
        }
        history.append(current)
        sync(force: true)
        selectedKey = initial.nodes.first?.key ?? ""
        editing = nil
        message = "Исходный рабочий процесс восстановлен. Отмена вернёт изменения."
    }

    private func focusNode(_ key: String) {
        selectedKey = key
        editing = nil
        guard let node = nodes.first(where: { $0.key == key }) else { return }
        focusToken += 1
        focusRequest = BlueprintFocusRequest(key: node.key, token: focusToken)
    }
}
