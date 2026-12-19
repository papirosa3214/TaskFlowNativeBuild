import SwiftUI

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
            let path = string(config["path"]) ?? ""
            let op = conditionLabel(string(config["op"]) ?? "exists")
            let expected = string(config["expected"]) ?? ""
            guard !path.isEmpty else { return kind.nodeDescription }
            return expected.isEmpty ? "\(path) — \(op)" : "\(path) \(op) \(expected)"
        case .text:
            if let text = string(config["text"]), !text.isEmpty { return text }
            return kind.nodeDescription
        case .attachment:
            if let paths = strings(config["paths"]), !paths.isEmpty { return "Файлы: \(paths.joined(separator: ", "))" }
            if let ids = strings(config["attachment_ids"]), !ids.isEmpty { return "Вложения: \(ids.joined(separator: ", "))" }
            return kind.nodeDescription
        case .wait:
            if let seconds = number(config["seconds"]) { return "Пауза: \(Int(seconds)) с" }
            if let until = string(config["until"]), !until.isEmpty { return "До \(until)" }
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

enum BlueprintRules {
    static let maxNodes = 20
    static let nodeWidth: CGFloat = 196
    static let nodeHeight: CGFloat = 166
    static let snap: CGFloat = 10
    static let stepX: CGFloat = 260
    static let stepY: CGFloat = 194
    static let minZoom: CGFloat = 0.3
    static let maxZoom: CGFloat = 1.5

    /// Дубликаты, петли, циклы и входящие в триггер запрещены — как в образце
    /// и на сервере фабрики (`factoryTemplateSchema.ts`).
    static func canConnect(from: String, to: String, nodes: [BlueprintNode], edges: [BlueprintEdge]) -> Bool {
        guard from != to else { return false }
        guard nodes.contains(where: { $0.key == from }) else { return false }
        guard let target = nodes.first(where: { $0.key == to }) else { return false }
        if target.kind == .trigger { return false }
        if edges.contains(where: { $0.from == from && $0.to == to }) { return false }
        return !reaches(from: to, target: from, edges: edges)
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

    /// Раскладка по колонкам слева направо (DAG): колонка = уровень, ряд = 194.
    static func layout(keys: [String], edges: [CoordinationBoard.Link]) -> [String: CGPoint] {
        let levels = CoordinationBoard.levels(slots: keys, edges: edges)
        var result: [String: CGPoint] = [:]
        for (levelIndex, level) in levels.enumerated() {
            for (row, key) in level.enumerated() {
                result[key] = CGPoint(x: 30 + CGFloat(levelIndex) * stepX, y: 80 + CGFloat(row) * stepY)
            }
        }
        return result
    }

    /// Горизонтальная кривая связи: правая точка узла-источника → левая цель.
    static func edgePath(from start: CGPoint, to end: CGPoint) -> Path {
        let distance = end.x - start.x
        let curvature: CGFloat = 0.25
        func offset(_ value: CGFloat) -> CGFloat {
            if value >= 0 { return 0.5 * value }
            return curvature * 25 * sqrt(-value)
        }
        let delta = offset(distance)
        let control1 = CGPoint(x: start.x + delta, y: start.y)
        let control2 = CGPoint(x: end.x - delta, y: end.y)
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end, control1: control1, control2: control2)
        return path
    }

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

// MARK: - Фон полотна

/// Точечная сетка и тёплый акцент сверху — как `.wb-canvas` в образце.
struct BlueprintCanvasBackdrop: View {
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.tfCardDeep
                Canvas { context, size in
                    var x: CGFloat = 9
                    while x < size.width {
                        var y: CGFloat = 9
                        while y < size.height {
                            let dot = Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                            context.fill(dot, with: .color(Color.tfSub.opacity(0.34)))
                            y += 18
                        }
                        x += 18
                    }
                }
                RadialGradient(colors: [Color.white.opacity(0.04), Color.clear],
                               center: .top, startRadius: 0, endRadius: max(1, proxy.size.width * 0.68))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Связи

struct BlueprintEdgesLayer: View {
    let nodes: [BlueprintNode]
    let edges: [BlueprintEdge]
    let selectedKey: String
    let animated: Bool
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animated || paused)) { timeline in
            Canvas { context, _ in
                let map = Dictionary(nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
                let phase = animated && !paused
                    ? -CGFloat(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6)) * 32
                    : 0
                for edge in edges {
                    guard let from = map[edge.from], let to = map[edge.to] else { continue }
                    let start = CGPoint(x: from.position.x + BlueprintRules.nodeWidth,
                                        y: from.position.y + BlueprintRules.nodeHeight / 2)
                    let end = CGPoint(x: to.position.x, y: to.position.y + BlueprintRules.nodeHeight / 2)
                    let path = BlueprintRules.edgePath(from: start, to: end)
                    context.stroke(path, with: .color(Color.white.opacity(0.08)),
                                   style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    let selected = edge.from == selectedKey || edge.to == selectedKey
                    let gradient = Gradient(colors: [Color.white.opacity(0.60), Color.white.opacity(0.24)])
                    context.stroke(path, with: .linearGradient(gradient, startPoint: start, endPoint: end),
                                   style: StrokeStyle(lineWidth: selected ? 5 : 2.5, lineCap: .round))
                    if animated && !paused {
                        context.stroke(path, with: .color(Color.tfText.opacity(0.45)),
                                       style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                                          dash: [3, 45], dashPhase: phase))
                    }
                    let radius: CGFloat = 4
                    let sourceDot = CGRect(x: start.x - radius, y: start.y - radius, width: radius * 2, height: radius * 2)
                    let targetDot = CGRect(x: end.x - radius, y: end.y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: sourceDot), with: .color(Color.white.opacity(0.60)))
                    context.fill(Path(ellipseIn: targetDot), with: .color(Color.white.opacity(0.60)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

struct BlueprintConnectPreview: View {
    let start: CGPoint
    let end: CGPoint
    let viewport: CGSize

    var body: some View {
        Canvas { context, _ in
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            context.stroke(path, with: .color(Color.white.opacity(0.65)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4]))
        }
        .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

// MARK: - Карточка узла и порты

struct BlueprintNodeView: View {
    let node: BlueprintNode
    let selected: Bool

    private var kindLine: String {
        if node.status == "pending" || node.status.isEmpty {
            return node.kind.title.uppercased()
        }
        let canvas = WorkflowCanvasNode(key: node.key, title: node.title, kind: node.kind, status: node.status)
        return "\(node.kind.title.uppercased()) · \(canvas.stateLabel.uppercased())"
    }

    private var statusTint: Color {
        switch node.status {
        case "running": .tfBlue
        case "failed", "blocked": .tfOrange
        case "succeeded": .tfGreen
        default: .tfSub
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                glyph
                VStack(alignment: .leading, spacing: 4) {
                    Text(node.title)
                        .tfText(.body)
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(kindLine)
                        .tfText(.caption)
                        .monospaced()
                        .tracking(0.8)
                        .foregroundStyle(node.status == "pending" ? Color.tfSub : statusTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .padding(.top, 15)
            .padding(.bottom, 12)

            Rectangle()
                .fill(Color.tfStroke.opacity(0.55))
                .frame(height: 1)

            VStack(alignment: .leading, spacing: 9) {
                Text(node.detail)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let tool = node.tool {
                    Text(tool)
                        .textCase(.uppercase)
                        .tfText(.caption)
                        .monospaced()
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .overlay {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(Color.tfStroke.opacity(0.7), lineWidth: 1)
                        }
                }
            }
            .padding(.horizontal, 13)
            .padding(.top, 10)
            .padding(.bottom, 12)

            Spacer(minLength: 0)
        }
        .frame(width: BlueprintRules.nodeWidth, height: BlueprintRules.nodeHeight, alignment: .topLeading)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.75), lineWidth: 2)
                    .padding(-4)
            }
        }
        .shadow(color: Color.black.opacity(0.32), radius: 12, x: 0, y: 7)
        .opacity(node.status == "skipped" || node.status == "cancelled" ? 0.45 : 1)
    }

    private var glyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.07))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.tfStroke.opacity(0.6), lineWidth: 1)
            Image(systemName: node.kind.symbol)
                .tfTypeFont(size: 16, weight: .semibold)
                .foregroundStyle(Color.tfSub)
        }
        .frame(width: 36, height: 36)
        .accessibilityHidden(true)
    }
}

struct BlueprintHandleView: View {
    let isSource: Bool
    let label: String
    var body: some View {
        ZStack {
            Circle()
                .fill(Color.tfSub)
                .frame(width: 12, height: 12)
                .overlay { Circle().strokeBorder(Color.tfCard, lineWidth: 2) }
            Color.clear
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .frame(width: 34, height: 34)
        .accessibilityLabel(label)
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
    var toolsBottomPadding: CGFloat = 16

    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @State private var previousWidth: CGFloat = 0
    @State private var motionPaused = false
    @State private var panStart: CGSize?
    @State private var pinchStart: (zoom: CGFloat, pan: CGSize)?
    @State private var nodeDrag: NodeDrag?
    @State private var connectDrag: ConnectDrag?

    private struct NodeDrag {
        let key: String
        let origin: CGPoint
    }

    private struct ConnectDrag {
        let from: String
        let point: CGPoint
    }

    private let animated = true

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let world = worldSize(viewport: viewport)
            ZStack(alignment: .topLeading) {
                BlueprintCanvasBackdrop()
                Color.clear
                    .frame(width: viewport.width, height: viewport.height)
                    .contentShape(Rectangle())
                    .gesture(panGesture)
                    .onTapGesture { if !selectedKey.isEmpty { onSelect("") } }
                worldLayer(viewport: viewport, worldSize: world)
                if let drag = connectDrag, let from = nodes.first(where: { $0.key == drag.from }) {
                    BlueprintConnectPreview(start: screenPoint(sourcePoint(of: from)), end: drag.point, viewport: viewport)
                }
                tools(viewport: viewport)
                    .padding(.leading, 16)
                    .padding(.top, 16)
                    .padding(.bottom, toolsBottomPadding)
                    .frame(width: viewport.width, height: viewport.height, alignment: .bottomLeading)
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .coordinateSpace(name: "blueprintCanvas")
            .simultaneousGesture(magnifyGesture(viewport: viewport))
            .accessibilityIdentifier("coord.board")
            .onAppear { applyInitialViewport(size: viewport) }
            .onChange(of: viewport) { _, newValue in applyInitialViewport(size: newValue) }
            .onChange(of: nodes.isEmpty) { _, isEmpty in if !isEmpty { applyInitialViewport(size: viewport, force: true) } }
            .onChange(of: focusRequest) { _, request in
                guard let request, let node = nodes.first(where: { $0.key == request.key }) else { return }
                zoom = 1
                pan = CGSize(width: viewport.width / 2 - (node.position.x + BlueprintRules.nodeWidth / 2),
                             height: viewport.height / 2 - (node.position.y + BlueprintRules.nodeHeight / 2))
            }
        }
    }

    private func worldSize(viewport: CGSize) -> CGSize {
        let maxX = nodes.map { abs($0.position.x) + BlueprintRules.nodeWidth }.max() ?? 0
        let maxY = nodes.map { abs($0.position.y) + BlueprintRules.nodeHeight }.max() ?? 0
        return CGSize(width: max(viewport.width, maxX + 400), height: max(viewport.height, maxY + 400))
    }

    @ViewBuilder
    private func worldLayer(viewport: CGSize, worldSize: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            BlueprintEdgesLayer(nodes: nodes, edges: edges, selectedKey: selectedKey,
                                animated: animated, paused: motionPaused)
            ForEach(nodes) { node in
                nodeLayer(node, viewport: viewport)
            }
        }
        .frame(width: worldSize.width, height: worldSize.height, alignment: .topLeading)
        .scaleEffect(zoom, anchor: .topLeading)
        .offset(x: pan.width, y: pan.height)
    }

    @ViewBuilder
    private func nodeLayer(_ node: BlueprintNode, viewport: CGSize) -> some View {
        BlueprintNodeView(node: node, selected: selectedKey == node.key)
            .position(x: node.position.x + BlueprintRules.nodeWidth / 2,
                      y: node.position.y + BlueprintRules.nodeHeight / 2)
            .onTapGesture { onSelect(node.key) }
            .gesture(dragGesture(node, viewport: viewport), isEnabled: editable)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(node.title). \(node.kind.title). \(node.detail)")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("coord.node.\(node.key)")
        BlueprintHandleView(isSource: false, label: "Вход узла \(node.title)")
            .position(x: node.position.x, y: node.position.y + BlueprintRules.nodeHeight / 2)
            .allowsHitTesting(false)
        BlueprintHandleView(isSource: true, label: "Выход узла \(node.title) — потяните к другому узлу")
            .position(x: node.position.x + BlueprintRules.nodeWidth, y: node.position.y + BlueprintRules.nodeHeight / 2)
            .allowsHitTesting(editable)
            .gesture(handleGesture(node), isEnabled: editable)
    }

    private func sourcePoint(of node: BlueprintNode) -> CGPoint {
        CGPoint(x: node.position.x + BlueprintRules.nodeWidth, y: node.position.y + BlueprintRules.nodeHeight / 2)
    }

    private func screenPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * zoom + pan.width, y: point.y * zoom + pan.height)
    }

    // MARK: Масштаб и виду «по размеру»

    private func applyInitialViewport(size: CGSize, force: Bool = false) {
        guard !nodes.isEmpty, size.width > 0, size.height > 0 else { return }
        guard force || previousWidth != size.width else { return }
        previousWidth = size.width
        if size.width < 600 {
            zoom = 0.9
            pan = CGSize(width: 24, height: 20)
        } else {
            fitAll(size: size, padding: 0.10, maxZoom: 1)
        }
    }

    private func fitAll(size: CGSize, padding: CGFloat, maxZoom: CGFloat) {
        guard !nodes.isEmpty, size.width > 0, size.height > 0 else { return }
        let minX = nodes.map(\.position.x).min() ?? 0
        let minY = nodes.map(\.position.y).min() ?? 0
        let maxX = nodes.map { $0.position.x + BlueprintRules.nodeWidth }.max() ?? BlueprintRules.nodeWidth
        let maxY = nodes.map { $0.position.y + BlueprintRules.nodeHeight }.max() ?? BlueprintRules.nodeHeight
        let contentWidth = max(1, maxX - minX)
        let contentHeight = max(1, maxY - minY)
        let availableWidth = max(1, size.width - size.width * padding * 2)
        let availableHeight = max(1, size.height - size.height * padding * 2)
        let scale = min(availableWidth / contentWidth, availableHeight / contentHeight, maxZoom)
        let newZoom = min(BlueprintRules.maxZoom, max(BlueprintRules.minZoom, scale))
        zoom = newZoom
        pan = CGSize(width: (size.width - contentWidth * newZoom) / 2 - minX * newZoom,
                     height: (size.height - contentHeight * newZoom) / 2 - minY * newZoom)
    }

    private func zoomBy(_ factor: CGFloat, viewport: CGSize) {
        let old = max(zoom, 0.001)
        let next = min(BlueprintRules.maxZoom, max(BlueprintRules.minZoom, old * factor))
        let center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let ratio = next / old
        pan = CGSize(width: center.x - (center.x - pan.width) * ratio,
                     height: center.y - (center.y - pan.height) * ratio)
        zoom = next
    }

    /// Нижний левый кластер как `.wb-tools`: −, «Вписать всё», +, пауза движения.
    private func tools(viewport: CGSize) -> some View {
        HStack(spacing: 3) {
            toolButton(label: "−", accessibility: "Уменьшить", identifier: "canvas.zoomOut") {
                zoomBy(1 / 1.2, viewport: viewport)
            }
            toolButton(label: "Вписать всё", accessibility: "Вписать всё", identifier: "canvas.fit") {
                fitAll(size: viewport, padding: 0.15, maxZoom: 1)
            }
            toolButton(label: "+", accessibility: "Увеличить", identifier: "canvas.zoomIn") {
                zoomBy(1.2, viewport: viewport)
            }
            if animated {
                toolButton(label: motionPaused ? "Продолжить движение" : "Пауза движения",
                           accessibility: motionPaused ? "Продолжить движение" : "Пауза движения",
                           identifier: "canvas.motion") {
                    motionPaused.toggle()
                }
            }
        }
        .padding(4)
        .background(Color.tfCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.tfStroke.opacity(0.7), lineWidth: 1)
        }
    }

    private func toolButton(label: String, accessibility: String, identifier: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(minWidth: 36, minHeight: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Жесты

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("blueprintCanvas"))
            .onChanged { value in
                guard pinchStart == nil, nodeDrag == nil else { return }
                if panStart == nil { panStart = pan }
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
                if pinchStart == nil { pinchStart = (zoom: zoom, pan: pan) }
                guard let start = pinchStart else { return }
                let newZoom = min(BlueprintRules.maxZoom, max(BlueprintRules.minZoom, start.zoom * value.magnification))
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
        DragGesture(minimumDistance: 2, coordinateSpace: .named("blueprintCanvas"))
            .onChanged { value in
                if nodeDrag == nil || nodeDrag?.key != node.key {
                    nodeDrag = NodeDrag(key: node.key, origin: node.position)
                }
                guard let drag = nodeDrag, drag.key == node.key else { return }
                let safeZoom = max(zoom, 0.001)
                var next = CGPoint(x: drag.origin.x + value.translation.width / safeZoom,
                                   y: drag.origin.y + value.translation.height / safeZoom)
                next.x = (next.x / BlueprintRules.snap).rounded() * BlueprintRules.snap
                next.y = (next.y / BlueprintRules.snap).rounded() * BlueprintRules.snap
                let inset: CGFloat = 4
                let minX = (inset - pan.width) / safeZoom
                let minY = (inset - pan.height) / safeZoom
                let maxX = (viewport.width - inset - pan.width) / safeZoom - BlueprintRules.nodeWidth
                let maxY = (viewport.height - inset - pan.height) / safeZoom - BlueprintRules.nodeHeight
                next.x = max(minX, min(next.x, max(minX, maxX)))
                next.y = max(minY, min(next.y, max(minY, maxY)))
                onMoveNode(node.key, next)
            }
            .onEnded { _ in nodeDrag = nil }
    }

    private func handleGesture(_ node: BlueprintNode) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("blueprintCanvas"))
            .onChanged { value in
                connectDrag = ConnectDrag(from: node.key, point: value.location)
            }
            .onEnded { value in
                defer { connectDrag = nil }
                let worldX = (value.location.x - pan.width) / max(zoom, 0.001)
                let worldY = (value.location.y - pan.height) / max(zoom, 0.001)
                let hit = nodes.first { target in
                    target.key != node.key && CGRect(
                        x: target.position.x - 12, y: target.position.y - 12,
                        width: BlueprintRules.nodeWidth + 24, height: BlueprintRules.nodeHeight + 24
                    ).contains(CGPoint(x: worldX, y: worldY))
                }
                if let hit { onConnect(node.key, hit.key) }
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
        VStack(alignment: .leading, spacing: 10) {
            Text("Название шага")
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
            TextField("Название шага", text: $editing.title)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.tfStroke.opacity(0.6), lineWidth: 1)
                }
                .accessibilityIdentifier("blueprint.edit.title")
            Text("Вид")
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
            Menu {
                ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                    Button(candidate.title) { editing.kind = candidate }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: editing.kind.symbol)
                        .tfTypeFont(size: 13, weight: .semibold)
                        .foregroundStyle(Color.tfSub)
                    Text(editing.kind.title)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .tfTypeFont(size: 11, weight: .regular)
                        .foregroundStyle(Color.tfSub)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.tfStroke.opacity(0.6), lineWidth: 1)
                }
            }
            .accessibilityIdentifier("blueprint.edit.kind")
            Text(editing.kind.nodeDescription)
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
            FactoryConfigFields(config: Binding(
                get: { editing.config },
                set: { editing.config = $0 }
            ), nodeKey: editing.key, kind: editing.kind)
            HStack(spacing: 8) {
                Button(action: onSave) {
                    BlueprintButtonLabel(title: "Сохранить шаг", primary: true)
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("blueprint.edit.save")
                Button(action: onCancel) {
                    BlueprintButtonLabel(title: "Отмена")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("blueprint.edit.cancel")
            }
        }
        .padding(14)
        .background(Color.tfBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.tfStroke.opacity(0.55), lineWidth: 1)
        }
    }
}

struct BlueprintButtonLabel: View {
    let title: String
    var primary = false
    var body: some View {
        Text(title)
            .tfText(.meta)
            .foregroundStyle(Color.tfText)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(primary ? Color.tfCard2 : Color.tfCard2,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.tfStroke.opacity(0.55), lineWidth: 1)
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
    @Binding var sourceKey: String
    @Binding var targetKey: String
    let onFocus: (String) -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    let onSave: () -> Void
    let onCancelEdit: () -> Void
    let onConnect: () -> Void
    let onRemoveEdge: (BlueprintEdge) -> Void
    let onReset: () -> Void

    @State private var showConnections = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if editable {
                selectionRow
                if editing != nil {
                    BlueprintEditForm(
                        editing: Binding(
                            get: { editing ?? BlueprintEditing(key: "", title: "", kind: .worker, config: [:]) },
                            set: { editing = $0 }
                        ),
                        busy: busy, onSave: onSave, onCancel: onCancelEdit
                    )
                }
                connectRow
            } else {
                readOnlyNotice
            }
            connectionsSection
            Text(message)
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("blueprint.message")
            Button(action: onReset) {
                Text("Восстановить исходный рабочий процесс")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .underline()
                    .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .disabled(!editable || busy || !canReset)
            .opacity(editable && canReset ? 1 : 0.45)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.tfCard, in: Rectangle())
        .overlay(alignment: .top) {
            Rectangle().fill(Color.tfStroke.opacity(0.5)).frame(height: 1)
        }
    }

    private var selectedTitle: String {
        selectedNode?.title ?? "Новый узел без связей"
    }

    private var selectionRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Вставить после / выбранный узел")
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
            Menu {
                Button("Новый узел без связей") { onFocus("") }
                ForEach(nodes) { node in
                    Button(node.title) { onFocus(node.key) }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedTitle)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .tfTypeFont(size: 11, weight: .regular)
                        .foregroundStyle(Color.tfSub)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.tfStroke.opacity(0.55), lineWidth: 1)
                }
            }
            .accessibilityIdentifier("blueprint.selected.pick")
            HStack(spacing: 8) {
                Button(action: onEdit) {
                    BlueprintButtonLabel(title: "Изменить шаг")
                }
                .buttonStyle(.plain)
                .disabled(selectedNode == nil || busy)
                .opacity(selectedNode == nil ? 0.45 : 1)
                .accessibilityIdentifier("blueprint.edit.open")
                Button(action: onRemove) {
                    BlueprintButtonLabel(title: "Удалить выбранный")
                }
                .buttonStyle(.plain)
                .disabled(selectedNode == nil || busy)
                .opacity(selectedNode == nil ? 0.45 : 1)
                .accessibilityIdentifier("blueprint.remove")
            }
        }
    }

    private var readOnlyNotice: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Только просмотр")
                .tfText(.action)
                .foregroundStyle(Color.tfText)
            if let selectedNode {
                Text("\(selectedNode.title) · \(selectedNode.kind.title)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                Text(selectedNode.detail)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            } else {
                Text("Правка недоступна во время запуска или без прав владельца.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }

    private func nodeTitle(_ key: String) -> String? {
        nodes.first(where: { $0.key == key })?.title
    }

    private var connectRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 10) {
                connectPicker(title: "Откуда", selection: $sourceKey, emptyLabel: "Выберите откуда")
                Text("→").tfText(.meta).foregroundStyle(Color.tfSub).padding(.bottom, 12)
                connectPicker(title: "Куда", selection: $targetKey, emptyLabel: "Выберите куда")
                connectButton
            }
            VStack(alignment: .leading, spacing: 10) {
                connectPicker(title: "Откуда", selection: $sourceKey, emptyLabel: "Выберите откуда")
                connectPicker(title: "Куда", selection: $targetKey, emptyLabel: "Выберите куда")
                connectButton
            }
        }
    }

    private func connectPicker(title: String, selection: Binding<String>, emptyLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .tfText(.caption)
                .foregroundStyle(Color.tfSub)
            Menu {
                Button(emptyLabel) { selection.wrappedValue = "" }
                ForEach(nodes) { node in
                    Button(node.title) { selection.wrappedValue = node.key }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(nodeTitle(selection.wrappedValue) ?? emptyLabel)
                        .tfText(.meta)
                        .foregroundStyle(selection.wrappedValue.isEmpty ? Color.tfSub : Color.tfText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .tfTypeFont(size: 11, weight: .regular)
                        .foregroundStyle(Color.tfSub)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.tfStroke.opacity(0.55), lineWidth: 1)
                }
            }
        }
    }

    private var connectButton: some View {
        Button(action: onConnect) {
            BlueprintButtonLabel(title: "Соединить узлы")
        }
        .buttonStyle(.plain)
        .disabled(!editable || busy || sourceKey.isEmpty || targetKey.isEmpty)
        .opacity(sourceKey.isEmpty || targetKey.isEmpty ? 0.45 : 1)
        .accessibilityIdentifier("blueprint.connect")
    }

    private var connectionsSection: some View {
        DisclosureGroup(isExpanded: $showConnections) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Тап по узлу выбирает его; перетаскивание узла двигает его по полотну в пределах видимой области. Тяните связь от правой точки к другому узлу или используйте форму соединения. Удаление шага восстанавливает связь соседей, если была одна входящая и одна исходящая связь; ветки соединяются вручную. Отмена правки возвращает последнее добавление, удаление или связь.")
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .fixedSize(horizontal: false, vertical: true)
                if edges.isEmpty {
                    Text("Связей пока нет.")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfSub)
                } else {
                    ForEach(edges) { edge in
                        HStack(spacing: 10) {
                            Text("\(nodeTitle(edge.from) ?? edge.from) → \(nodeTitle(edge.to) ?? edge.to)")
                                .tfText(.caption)
                                .foregroundStyle(Color.tfText)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                            if editable {
                                Button("Удалить") { onRemoveEdge(edge) }
                                    .buttonStyle(.plain)
                                    .tfText(.caption)
                                    .foregroundStyle(Color.tfSub)
                                    .disabled(busy)
                                    .accessibilityIdentifier("blueprint.edge.remove.\(edge.id)")
                            }
                        }
                        .padding(.vertical, 6)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.tfStroke.opacity(0.45)).frame(height: 1)
                        }
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            Text("Связи (\(edges.count)) и подсказка")
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
        }
        .tint(Color.tfSub)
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
    @State private var editing: BlueprintEditing?
    @State private var sourceKey = ""
    @State private var targetKey = ""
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

    private var exportText: String {
        let nodeObjects: [[String: Any]] = nodes.map { node in
            var data: [String: Any] = [
                "label": node.title,
                "kind": node.kind.rawValue,
                "detail": node.detail,
            ]
            if let tool = node.tool { data["tool"] = tool }
            return [
                "id": node.key,
                "type": "blueprint",
                "position": ["x": Double(node.position.x), "y": Double(node.position.y)],
                "data": data,
            ]
        }
        let edgeObjects: [[String: Any]] = edges.map { edge in
            ["id": edge.id, "source": edge.from, "target": edge.to, "type": "blueprint"]
        }
        let root: [String: Any] = ["nodes": nodeObjects, "edges": edgeObjects]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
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
    }

    // MARK: Шапка

    private var header: some View {
        Group {
            if width > 0 && width < 480 {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        headerMark
                        headerHeading
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        addNodeHeaderButton
                        undoButton
                        exportButton
                    }
                }
            } else {
                HStack(spacing: 12) {
                    headerMark
                    headerHeading
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        addNodeHeaderButton
                        undoButton
                        exportButton
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Color.tfCard, in: Rectangle())
    }

    private var headerMark: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.tfCard2)
            Text("+")
                .tfText(.title)
                .foregroundStyle(Color.tfText)
        }
        .frame(width: 36, height: 36)
        .accessibilityHidden(true)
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

    private var addNodeHeaderButton: some View {
        Button {
            Task { await addNode(kind: .worker, editNow: true) }
        } label: {
            BlueprintButtonLabel(title: "+ Исполнитель")
        }
        .buttonStyle(.plain)
        .disabled(!editable || busy || nodes.count >= BlueprintRules.maxNodes)
        .opacity(editable ? 1 : 0.45)
        .accessibilityIdentifier("blueprint.add.worker.header")
    }

    private var undoButton: some View {
        Button {
            Task { await undo() }
        } label: {
            BlueprintButtonLabel(title: "Отменить")
        }
        .buttonStyle(.plain)
        .disabled(!editable || busy || history.isEmpty)
        .opacity(history.isEmpty ? 0.45 : 1)
        .accessibilityIdentifier("blueprint.undo")
    }

    private var exportButton: some View {
        ShareLink(item: exportText) {
            BlueprintButtonLabel(title: "Экспорт JSON ↗")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("blueprint.export")
    }

    /// Строка выбора шаблона, импорта схемы и запуска — сервисная обвязка
    /// приложения вокруг полотна.
    private var chromeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if isOwner {
                    Menu {
                        ForEach(model.factory.publishedTemplates) { template in
                            Button("\(template.name) · v\(template.version)") {
                                Task { await model.factory.chooseTemplate(template.slug) }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(model.factory.currentTemplateName)
                                .tfText(.caption)
                                .foregroundStyle(Color.tfText)
                            Image(systemName: "chevron.down")
                                .tfTypeFont(size: 10, weight: .regular)
                                .foregroundStyle(Color.tfSub)
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(Color.tfCard2, in: Capsule())
                    }
                    .accessibilityIdentifier("factory.template.pick")
                    Button { showImport = true } label: {
                        Image(systemName: "square.and.arrow.down")
                            .tfTypeFont(size: 14, weight: .regular)
                            .foregroundStyle(Color.tfText)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Импорт схемы")
                    .accessibilityIdentifier("factory.import")
                }
                if let status = model.factory.detail?.run.status {
                    Text(factoryRunStatusTitle(status))
                        .tfText(.caption)
                        .foregroundStyle(status == "waiting_owner" ? Color.tfOrange : Color.tfSub)
                        .lineLimit(1)
                }
                if isOwner, let run = model.factory.detail?.run {
                    if run.status == "waiting_owner" {
                        Button("Отклонить") { Task { await model.factory.decide(run, approve: false, taskID: taskID) } }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("Одобрить") { Task { await model.factory.decide(run, approve: true, taskID: taskID) } }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.tfCard2)
                            .controlSize(.small)
                    }
                    if model.factory.runActive {
                        Button("Отменить") { Task { await model.factory.cancelRun(run, taskID: taskID) } }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }
                if isOwner, !model.factory.runActive, model.factory.template != nil {
                    Button("Запустить") { Task { await model.factory.start(taskID: taskID) } }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.tfCard2)
                        .controlSize(.small)
                        .accessibilityIdentifier("factory.start")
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
                    selectedKey = key
                    editing = nil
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
                }
            )
            .frame(height: canvasHeight)

            statusBar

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
                sourceKey: $sourceKey,
                targetKey: $targetKey,
                onFocus: { key in focusNode(key) },
                onEdit: { openEditor() },
                onRemove: { Task { await removeSelected() } },
                onSave: { Task { await saveEditing() } },
                onCancelEdit: { editing = nil },
                onConnect: { Task { await connectFromForm() } },
                onRemoveEdge: { edge in Task { await removeEdge(edge) } },
                onReset: { Task { await restoreInitial() } }
            )
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle().fill(Color.tfSub).frame(width: 6, height: 6)
                Text("\(nodes.count) узлов · \(edges.count) связей")
                    .tfText(.caption)
                    .monospaced()
                    .foregroundStyle(Color.tfSub)
            }
            Spacer(minLength: 8)
            Text("Локальное полотно · сервисы не подключены")
                .tfText(.caption)
                .monospaced()
                .foregroundStyle(Color.tfSub)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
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
            editing = nil
            sourceKey = ""
            targetKey = ""
            focusRequest = nil
        }
        let incoming = model.canvasNodes
        let links = model.canvasEdges
        let layout = BlueprintRules.layout(keys: incoming.map(\.key), edges: links)
        var nextNodes: [BlueprintNode] = []
        for item in incoming {
            let definition = model.nodeDef(for: item.key)
            let kind = definition?.kind ?? item.kind ?? .worker
            let config = definition?.config ?? [:]
            let position = positions[item.key] ?? layout[item.key] ?? CGPoint(x: 30, y: 80)
            positions[item.key] = position
            nextNodes.append(BlueprintNode(key: item.key, title: item.title, kind: kind,
                                           config: config, position: position, status: item.status))
        }
        let nextEdges = model.canvasEdgeDefs.map {
            BlueprintEdge(from: $0.from, to: $0.to, when: $0.when, artifactKey: $0.artifactKey)
        }
        nodes = nextNodes
        edges = nextEdges
        if !sourceKey.isEmpty && !nextNodes.contains(where: { $0.key == sourceKey }) { sourceKey = "" }
        if !targetKey.isEmpty && !nextNodes.contains(where: { $0.key == targetKey }) { targetKey = "" }
        if initialSnapshot == nil {
            initialSnapshot = BlueprintSnapshot(nodes: nextNodes, edges: nextEdges)
            if selectedKey.isEmpty, let first = nextNodes.first { selectedKey = first.key }
        }
        if let key = editing?.key, !nextNodes.contains(where: { $0.key == key }) { editing = nil }
        syncedFingerprint = fingerprint
    }

    // MARK: Операции с графом

    private static func addEdgeOp(from: String, to: String) -> JSONValue {
        .object([
            "op": .string("add_edge"),
            "edge": .object(["from": .string(from), "to": .string(to), "when": .string("on_success")]),
        ])
    }

    private static func removeEdgeOp(from: String, to: String) -> JSONValue {
        .object(["op": .string("remove_edge"), "from": .string(from), "to": .string(to)])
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

    private func addNode(kind: FactoryNodeKind, editNow: Bool) async {
        guard editable, !busy else { return }
        if nodes.count >= BlueprintRules.maxNodes {
            message = "Полотно поддерживает до 20 узлов. Удалите узел, чтобы добавить новый."
            return
        }
        let selected = selectedNode
        let key = BlueprintRules.nextKey(existing: Set(nodes.map(\.key)))
        let label = kind.title
        var position = selected.map {
            CGPoint(x: $0.position.x + BlueprintRules.stepX, y: $0.position.y)
        } ?? CGPoint(x: 30, y: 80)
        while nodes.contains(where: {
            abs($0.position.x - position.x) < 212 && abs($0.position.y - position.y) < 184
        }) {
            position.y += BlueprintRules.stepY
        }
        var ops: [JSONValue] = [.object([
            "op": .string("add_node"),
            "node": .object([
                "key": .string(key),
                "kind": .string(kind.rawValue),
                "title": .string(label),
                "config": .object([:]),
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
                editing = BlueprintEditing(key: key, title: label, kind: kind, config: [:])
            }
        }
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
        guard editable, !busy, let node = selectedNode else { return }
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
            editing = nil
        }
    }

    private func connect(from: String, to: String) async {
        guard editable, !busy else { return }
        guard BlueprintRules.canConnect(from: from, to: to, nodes: nodes, edges: edges) else {
            message = "Нельзя соединить: нужны два разных узла, без существующей связи и цикла; в триггер входящих связей нет."
            return
        }
        _ = await commit([Self.addEdgeOp(from: from, to: to)], success: "Связь добавлена.")
    }

    private func connectFromForm() async {
        guard !sourceKey.isEmpty, !targetKey.isEmpty else { return }
        await connect(from: sourceKey, to: targetKey)
    }

    private func removeEdge(_ edge: BlueprintEdge) async {
        _ = await commit([Self.removeEdgeOp(from: edge.from, to: edge.to)], success: "Связь удалена.")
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
