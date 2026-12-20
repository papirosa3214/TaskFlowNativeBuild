import SwiftUI
import UIKit

/// Узел полотна рабочего процесса: фабричный узел с видом и статусом попытки.
/// Раньше полотном рисовались шаги плана совместной работы
/// (`ApiCollaborationPlanNode`); теперь те же полотно, раскладка и плюсы
/// работают на узлах фабрики с логикой по виду.
struct WorkflowCanvasNode: Identifiable, Hashable {
    let key: String
    let title: String
    let kind: FactoryNodeKind?
    /// Статус фабричной попытки (`succeeded`, `running`, …) или `pending`
    /// у узла шаблона до запуска.
    let status: String

    var id: String { key }
    var isDone: Bool { status == "succeeded" }
    var isActive: Bool { status == "running" }
    var isSkipped: Bool { status == "skipped" || status == "cancelled" }
    var needsOwner: Bool { status == "blocked" }
    /// Узел ещё не стартовал: перед ним можно вставлять этапы.
    var isPending: Bool { status == "pending" || status == "queued" }

    /// Цвет, подпись и значок состояния — из общей палитры графа.
    var style: WorkflowStatusStyle { WorkflowStatusStyle(status) }
    var stateLabel: String { style.label }
}

/// Полотно графа: сверху вниз, параллельные рядом. Раскладку считает
/// `CoordinationBoard` по ключам узлов и рёбер; владелец меняет граф,
/// а не двигает карточки. То же полотно, что было у плана совместной
/// работы, но узлы — фабричные, с видами.
struct WorkflowGraphCanvas: View {
    let nodes: [WorkflowCanvasNode]
    let edges: [CoordinationBoard.Link]
    let editable: Bool
    let onSelect: (String) -> Void
    let onAdd: (CoordinationBoard.StepPreset) -> Void
    @Binding var zoom: CGFloat
    @Binding var pan: CGSize
    var fitTopInset: CGFloat = 0
    var fitHorizontalInset: CGFloat = 0
    var fitBottomInset: CGFloat = 0
    var fitRequest: Int = 0
    var onFitTargetChange: (CoordinationBoard.Fit) -> Void = { _ in }

    @ScaledMetric(relativeTo: .body) private var cardHeight: CGFloat = TFGraph.compactSize.height
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = TFGraph.compactSize.width
    @State private var dragStart: CGSize?
    @State private var pinchStart: (zoom: CGFloat, pan: CGSize)?
    @State private var fitKey: String?
    /// «По размеру» при первой загрузке графа — один раз. Дальше полотно
    /// не перефиттится от каждой правки (как в n8n: вид двигает владелец,
    /// кнопка «По размеру» возвращает вручную), иначе граф прыгает.
    @State private var didFitContent = false

    private var nodeByKey: [String: WorkflowCanvasNode] {
        Dictionary(nodes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var metrics: CoordinationBoard.Metrics {
        CoordinationBoard.Metrics(cardWidth: cardWidth, cardHeight: cardHeight, columnGap: TFSpacing.md,
                                  levelGap: 44, plusSize: TFHitTarget.min)
    }

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let slots = nodes.map(\.key)
            let levels = CoordinationBoard.levels(slots: slots, edges: edges)
            let layout = CoordinationBoard.layout(
                levels: levels, metrics: metrics, editable: editable,
                minWidth: max(0, viewport.width - TFSpacing.screenHorizontal * 2),
                trigger: true
            )
            let links = CoordinationBoard.visibleLinks(slots: Set(slots), edges: edges)
            ZStack(alignment: .topLeading) {
                canvas(levels: levels, links: links, layout: layout)
                    .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .offset(x: pan.width, y: pan.height)
                if editable {
                    pluses(levels: levels, links: links, layout: layout, zoom: zoom, pan: pan)
                }
                zoomControls(viewport: viewport, contentSize: layout.size)
                    .padding(.leading, TFSpacing.sm)
                    .padding(.bottom, TFSpacing.sm)
                    .frame(width: viewport.width, height: viewport.height, alignment: .bottomLeading)
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(magnifyGesture(in: viewport))
            .onAppear { fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitRequest) { _, _ in applyFit(size: layout.size, viewport: viewport, animated: true) }
            .onChange(of: viewport) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: nodes.isEmpty) { _, empty in
                if !empty && !didFitContent {
                    didFitContent = true
                    applyFit(size: layout.size, viewport: viewport, animated: false)
                }
            }
            .onChange(of: fitTopInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitBottomInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: fitHorizontalInset) { _, _ in fitIfNeeded(size: layout.size, viewport: viewport) }
            .onChange(of: layout.size) { onFitTargetChange(currentFit(size: $0, viewport: viewport)) }
        }
        .accessibilityIdentifier("coord.board")
    }

    private func currentFit(size: CGSize, viewport: CGSize) -> CoordinationBoard.Fit {
        CoordinationBoard.fit(size: size, viewport: viewport, topInset: fitTopInset,
                              horizontalInset: fitHorizontalInset, bottomInset: fitBottomInset)
    }

    private func fitIfNeeded(size: CGSize, viewport: CGSize) {
        let key = "\(Int(viewport.width.rounded()))x\(Int(viewport.height.rounded())):\(Int(fitTopInset.rounded())):\(Int(fitHorizontalInset.rounded())):\(Int(fitBottomInset.rounded()))"
        guard fitKey != key else { return }
        fitKey = key
        applyFit(size: size, viewport: viewport, animated: false)
    }

    private func applyFit(size: CGSize, viewport: CGSize, animated: Bool) {
        let fit = currentFit(size: size, viewport: viewport)
        let update = { zoom = fit.zoom; pan = fit.pan }
        if animated { withAnimation(.snappy(duration: 0.2)) { update() } } else { update() }
        onFitTargetChange(fit)
    }

    private func canvas(levels: [[String]], links: [CoordinationBoard.Link],
                        layout: CoordinationBoard.Layout) -> some View {
        ZStack(alignment: .topLeading) {
            // Сетка — часть полотна (как в n8n): едет вместе с узлами
            // при панораме и зуме, а не висит неподвижно под окном.
            WorkflowGridBackground()
                .frame(width: layout.size.width, height: layout.size.height)
            edgeLayer(links: links, layout: layout)
                .frame(width: layout.size.width, height: layout.size.height)
            if let trigger = layout.triggerCenter {
                triggerNode.position(trigger)
            }
            ForEach(levels.flatMap { $0 }, id: \.self) { key in
                if let node = nodeByKey[key], let center = layout.centers[key] {
                    card(node).position(center)
                }
            }
        }
    }

    /// Все связи одним слоем: от триггера к корням и между узлами.
    /// Стиль связи читается из состояний её концов.
    private func edgeLayer(links: [CoordinationBoard.Link], layout: CoordinationBoard.Layout) -> some View {
        var edges: [WorkflowEdgeLayer.Edge] = []
        if let trigger = layout.triggerCenter {
            for root in layout.rootSlots {
                guard let center = layout.centers[root] else { continue }
                edges.append(WorkflowEdgeLayer.Edge(
                    id: "trigger->\(root)",
                    from: CGPoint(x: trigger.x, y: trigger.y + CoordinationBoard.triggerSize.height / 2),
                    to: CGPoint(x: center.x, y: center.y - cardHeight / 2)
                ))
            }
        }
        for link in links {
            guard let from = layout.centers[link.from], let to = layout.centers[link.to] else { continue }
            edges.append(WorkflowEdgeLayer.Edge(
                id: "\(link.from)->\(link.to)",
                from: CGPoint(x: from.x, y: from.y + cardHeight / 2),
                to: CGPoint(x: to.x, y: to.y - cardHeight / 2),
                style: edgeStyle(from: link.from, to: link.to)
            ))
        }
        return WorkflowEdgeLayer(edges: edges, orientation: .vertical)
    }

    private func edgeStyle(from: String, to: String) -> WorkflowEdgeStyle {
        if nodeByKey[from]?.isActive == true || nodeByKey[to]?.isActive == true { return .active }
        if nodeByKey[from]?.status == "failed" || nodeByKey[to]?.status == "failed" { return .error }
        return .normal
    }

    private var triggerNode: some View {
        HStack(spacing: TFSpacing.xs) {
            Image(systemName: "bolt.fill")
                .tfTypeFont(size: 13, weight: .semibold)
                .foregroundStyle(Color.tfOrange)
                .frame(width: 28, height: 28)
                .background(Color.tfOrange.opacity(0.16), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.tfOrange.opacity(0.28), lineWidth: 1)
                }
            VStack(alignment: .leading, spacing: 0) {
                Text("Триггер").tfText(.action).foregroundStyle(Color.tfText)
                Text("Запуск задачи").tfText(.caption).foregroundStyle(Color.tfSub).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TFSpacing.sm)
        .frame(width: CoordinationBoard.triggerSize.width, height: CoordinationBoard.triggerSize.height)
        .background(
            RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                .fill(Color.tfCard2)
        )
        .overlay {
            RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                .strokeBorder(Color.tfSub.opacity(0.25), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 8, x: 0, y: 3)
        .overlay(alignment: .bottom) { portDot.offset(y: TFGraph.portDot / 2) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coord.trigger")
    }

    private var portDot: some View {
        Circle()
            .fill(Color.tfCardDeep)
            .frame(width: TFGraph.portDot, height: TFGraph.portDot)
            .overlay { Circle().strokeBorder(Color.tfSub.opacity(0.75), lineWidth: 1.5) }
    }

    /// Панель масштаба в духе n8n: минус, процент, плюс, «по размеру».
    private func zoomControls(viewport: CGSize, contentSize: CGSize) -> some View {
        WorkflowZoomChrome(
            zoom: zoom,
            onZoomOut: { changeZoom(1 / TFGraph.zoomStep, viewport: viewport) },
            onZoomIn: { changeZoom(TFGraph.zoomStep, viewport: viewport) },
            onFit: { applyFit(size: contentSize, viewport: viewport, animated: true) }
        )
    }

    private func changeZoom(_ factor: CGFloat, viewport: CGSize) {
        let old = max(zoom, 0.001)
        let next = min(TFGraph.zoom.upperBound, max(TFGraph.zoom.lowerBound, old * factor))
        let center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let ratio = next / old
        pan = CGSize(width: center.x - (center.x - pan.width) * ratio,
                     height: center.y - (center.y - pan.height) * ratio)
        zoom = next
    }

    private func card(_ node: WorkflowCanvasNode) -> some View {
        Button { onSelect(node.key) } label: {
            WorkflowNodeCard(title: node.title, kind: node.kind, status: node.status,
                             size: CGSize(width: cardWidth, height: cardHeight))
                .overlay(alignment: .top) { portDot.offset(y: -TFGraph.portDot / 2) }
                .overlay(alignment: .bottom) { portDot.offset(y: TFGraph.portDot / 2) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("coord.node.\(node.key)")
    }

    /// Плюсы не масштабируются вместе с полотном: зона нажатия всегда 44×44.
    @ViewBuilder
    private func pluses(levels: [[String]], links: [CoordinationBoard.Link],
                        layout: CoordinationBoard.Layout, zoom: CGFloat, pan: CGSize) -> some View {
        let pending = Set(nodes.filter(\.isPending).map(\.key))
        let order = nodes.map(\.key)
        let levelOf = levels.enumerated().reduce(into: [String: Int]()) { result, entry in
            for slot in entry.element { result[slot] = entry.offset }
        }
        ForEach(links.filter { pending.contains($0.to) && levelOf[$0.to] == (levelOf[$0.from] ?? -2) + 1 }, id: \.self) { link in
            if let from = layout.centers[link.from], let to = layout.centers[link.to] {
                plus(label: "Вставить этап между") {
                    onAdd(CoordinationBoard.insert(between: link.from, and: link.to))
                }
                .position(screenPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2, zoom: zoom, pan: pan))
            }
        }
        ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
            if index < layout.besidePlus.count {
                plus(label: "Добавить параллельный этап") {
                    onAdd(CoordinationBoard.beside(level: level, order: order, edges: edges, pending: pending))
                }
                .position(screenPoint(layout.besidePlus[index], zoom: zoom, pan: pan))
            }
        }
        if let end = layout.endPlus {
            plus(label: "Добавить этап в конец") {
                onAdd(CoordinationBoard.atEnd(slots: order, edges: edges))
            }
            .position(screenPoint(end, zoom: zoom, pan: pan))
        }
    }

    private func screenPoint(x: CGFloat, y: CGFloat, zoom: CGFloat, pan: CGSize) -> CGPoint {
        CGPoint(x: pan.width + x * zoom, y: pan.height + y * zoom)
    }

    private func screenPoint(_ point: CGPoint, zoom: CGFloat, pan: CGSize) -> CGPoint {
        screenPoint(x: point.x, y: point.y, zoom: zoom, pan: pan)
    }

    private func plus(label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .tfTypeFont(size: 14, weight: .semibold)
                .foregroundStyle(Color.tfText)
                .frame(width: 28, height: 28)
                .background(Color.tfCard2, in: Circle())
                .overlay { Circle().strokeBorder(Color.tfDim.opacity(0.45), lineWidth: 1) }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier("coord.plus")
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard pinchStart == nil else { return }
                if dragStart == nil { dragStart = pan }
                let start = dragStart ?? pan
                pan = CGSize(width: start.width + value.translation.width,
                             height: start.height + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func magnifyGesture(in viewport: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                guard dragStart == nil else { return }
                if pinchStart == nil { pinchStart = (zoom: zoom, pan: pan) }
                guard let start = pinchStart else { return }
                let newZoom = min(TFGraph.zoom.upperBound, max(TFGraph.zoom.lowerBound, start.zoom * value.magnification))
                let anchor = CGPoint(x: value.startAnchor.x * viewport.width,
                                     y: value.startAnchor.y * viewport.height)
                let ratio = newZoom / max(start.zoom, 0.001)
                pan = CGSize(width: anchor.x - (anchor.x - start.pan.width) * ratio,
                             height: anchor.y - (anchor.y - start.pan.height) * ratio)
                zoom = newZoom
            }
            .onEnded { _ in pinchStart = nil }
    }
}

/// Поля конфига узла под его вид. Остальные ключи конфига не трогаются.
struct FactoryConfigFields: View {
    @Binding var config: [String: JSONValue]
    let nodeKey: String
    let kind: FactoryNodeKind

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            switch kind {
            case .trigger:
                field(key: "event", placeholder: "Событие (event), например task.created")
                field(key: "events", placeholder: "События через пробел (events)", isList: true)
            case .context:
                field(key: "sources", placeholder: "Источники через пробел (sources)", isList: true)
            case .script:
                field(key: "builtin", placeholder: "Встроенный скрипт (builtin, например noop)")
                field(key: "command", placeholder: "Команда: git log -1", isList: true)
            case .wait:
                field(key: "seconds", placeholder: "Секунды паузы (0–300)", isNumber: true)
                field(key: "until", placeholder: "Ждать до (ISO-дата/время)")
            case .loop:
                field(key: "builtin", placeholder: "Скрипт цикла (builtin)")
                field(key: "max_iterations", placeholder: "Макс. итераций (1–50)", isNumber: true)
                operatorMenu(label: "Условие повтора:")
                field(key: "path", placeholder: "Поле результата, например status")
                field(key: "top_key", placeholder: "Ключ верхнего результата (top_key)")
            case .condition:
                field(key: "path", placeholder: "Поле результата, например status")
                operatorMenu(label: "Условие:")
                if conditionNeedsValue {
                    field(key: "expected", placeholder: "Значение")
                }
                field(key: "source", placeholder: "Источник (source), если не предыдущий узел")
                field(key: "true_key", placeholder: "Ветка «да» (true_key)")
                field(key: "false_key", placeholder: "Ветка «нет» (false_key)")
            case .skill:
                field(key: "skill_id", placeholder: "Навык (skill_id): task-execute или task-review")
                field(key: "prompt", placeholder: "Запрос навыку (prompt)")
                field(key: "tool_preset", placeholder: "Набор инструментов (tool_preset)")
            case .worker:
                field(key: "skill_id", placeholder: "Навык (skill_id)")
                field(key: "instruction", placeholder: "Инструкция")
                field(key: "prompt", placeholder: "Запрос (prompt)")
                field(key: "tool_preset", placeholder: "Набор инструментов (tool_preset)")
            case .text:
                field(key: "text", placeholder: "Текст узла")
                field(key: "from_input", placeholder: "Входное поле (from_input)")
                field(key: "format", placeholder: "Формат результата (format)")
            case .merge:
                field(key: "include", placeholder: "Ветки через пробел (include)", isList: true)
                mergeModeMenu
            case .attachment:
                field(key: "paths", placeholder: "Пути через пробел (paths)", isList: true)
                field(key: "attachment_ids", placeholder: "ID вложений через пробел", isList: true)
                boolMenu(key: "include_task_attachments", label: "Вложения задачи", onText: "Да", offText: "Нет")
            }
        }
    }

    /// Операторы условия как в n8n: выбирается человеческим списком,
    /// в конфиг пишется сырой op серверного исполнителя.
    private static let conditionOperators: [(raw: String, label: String)] = [
        ("exists", "Заполнено"),
        ("not_exists", "Не заполнено"),
        ("empty", "Пустое"),
        ("non_empty", "Не пустое"),
        ("equals", "Равно"),
        ("not_equals", "Не равно"),
        ("contains", "Содержит"),
        ("gt", "Больше"),
        ("gte", "Больше или равно"),
        ("lt", "Меньше"),
        ("lte", "Меньше или равно"),
        ("matches", "Совпадает с шаблоном"),
    ]

    private var conditionOp: String {
        if case .string(let value) = config["op"] { return value }
        return "exists"
    }

    private var conditionNeedsValue: Bool {
        !["exists", "not_exists", "empty", "non_empty"].contains(conditionOp)
    }

    private func operatorMenu(label: String) -> some View {
        HStack(spacing: TFSpacing.sm) {
            Text(label).tfText(.meta).foregroundStyle(Color.tfSub)
            Menu {
                ForEach(Self.conditionOperators, id: \.raw) { entry in
                    Button(entry.label) { config["op"] = .string(entry.raw) }
                }
            } label: {
                Text(Self.conditionOperators.first(where: { $0.raw == conditionOp })?.label ?? conditionOp)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).op")
            Spacer()
        }
    }

    private var mergeMode: String {
        if case .string(let value) = config["mode"] { return value }
        return "all"
    }

    private var mergeModeMenu: some View {
        HStack(spacing: TFSpacing.sm) {
            Text("Режим слияния:").tfText(.meta).foregroundStyle(Color.tfSub)
            Menu {
                Button("Все ветки (all)") { config["mode"] = .string("all") }
                Button("Любая ветка (any)") { config["mode"] = .string("any") }
            } label: {
                Text(mergeMode == "any" ? "Любая ветка (any)" : "Все ветки (all)")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).mode")
            Spacer()
        }
    }

    private func boolMenu(key: String, label: String, onText: String, offText: String) -> some View {
        let current: Bool = {
            if case .bool(let value) = config[key] { return value }
            return false
        }()
        return HStack(spacing: TFSpacing.sm) {
            Text(label).tfText(.meta).foregroundStyle(Color.tfSub)
            Menu {
                Button(onText) { config[key] = .bool(true) }
                Button(offText) { config[key] = .bool(false) }
            } label: {
                Text(current ? onText : offText)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
            Spacer()
        }
    }

    private func field(key: String, placeholder: String, isNumber: Bool = false, isList: Bool = false) -> some View {
        TextField(placeholder, text: binding(key: key, isNumber: isNumber, isList: isList))
            .tfText(.body)
            .foregroundStyle(Color.tfText)
            .padding(TFSpacing.sm)
            .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
    }

    private func binding(key: String, isNumber: Bool, isList: Bool) -> Binding<String> {
        Binding(
            get: {
                switch config[key] {
                case .string(let value): return value
                case .number(let value): return String(Int(value))
                case .array(let parts):
                    return parts.compactMap { part -> String? in
                        if case .string(let value) = part { return value }
                        return nil
                    }.joined(separator: " ")
                default: return ""
                }
            },
            set: { raw in
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    config[key] = nil
                } else if isList {
                    config[key] = .array(value.split(whereSeparator: { $0.isWhitespace }).map { .string(String($0)) })
                } else if isNumber, let number = Double(value) {
                    config[key] = .number(number)
                } else {
                    config[key] = .string(value)
                }
            })
    }
}

func factoryJSONText(_ value: JSONValue) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return "—" }
    return text
}

/// Шторка узла графа: вид и конфиг правятся для владельца, статус попытки
/// и артефакты показываются из снимка запуска.
struct FactoryNodeSheet: View {
    let nodeKey: String
    let statusLabel: String?
    let statusError: String?
    let output: JSONValue?
    let artifacts: [ApiFactoryArtifact]
    let editable: Bool
    let onSave: (_ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?
    let onRemove: () async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var kind: FactoryNodeKind
    @State private var config: [String: JSONValue]
    @State private var saving = false
    @State private var error: String?
    @State private var confirmRemove = false

    init(nodeKey: String, title: String, kind: FactoryNodeKind, config: [String: JSONValue],
         statusLabel: String?, statusError: String?, output: JSONValue?,
         artifacts: [ApiFactoryArtifact], editable: Bool,
         onSave: @escaping (_ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?,
         onRemove: @escaping () async -> String?) {
        self.nodeKey = nodeKey
        self.statusLabel = statusLabel
        self.statusError = statusError
        self.output = output
        self.artifacts = artifacts
        self.editable = editable
        self.onSave = onSave
        self.onRemove = onRemove
        _title = State(initialValue: title)
        _kind = State(initialValue: kind)
        _config = State(initialValue: config)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if let statusLabel {
                        VStack(alignment: .leading, spacing: TFSpacing.xs) {
                            Text("Статус: \(statusLabel)").tfText(.action).foregroundStyle(Color.tfText)
                            if let statusError, !statusError.isEmpty {
                                TFErrorBanner(statusError, variant: .block)
                            }
                            if let output {
                                Text(factoryJSONText(output)).tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                            ForEach(artifacts) { artifact in
                                Text("\(artifact.artifactKey): \(artifact.summary)")
                                    .tfText(.meta).foregroundStyle(Color.tfSub)
                            }
                        }
                        .padding(TFSpacing.sm)
                        .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                    }
                    if editable {
                        TextField("Название узла", text: $title)
                            .tfText(.body)
                            .foregroundStyle(Color.tfText)
                            .padding(TFSpacing.sm)
                            .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                            .accessibilityIdentifier("factory.node.title.\(nodeKey)")
                        HStack(spacing: TFSpacing.sm) {
                            Image(systemName: kind.symbol).foregroundStyle(Color.tfSub)
                            Menu {
                                ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                                    Button(candidate.title) { kind = candidate }
                                }
                            } label: {
                                Text("Вид: \(kind.title)").tfText(.meta).foregroundStyle(Color.tfText)
                            }
                            .accessibilityIdentifier("factory.node.kind.\(nodeKey)")
                            Spacer()
                        }
                        FactoryConfigFields(config: $config, nodeKey: nodeKey, kind: kind)
                        Button(role: .destructive) { confirmRemove = true } label: {
                            Label("Удалить узел", systemImage: "trash")
                        }
                        .accessibilityIdentifier("factory.node.remove.\(nodeKey)")
                    } else {
                        Text("\(kind.title)").tfText(.action).foregroundStyle(Color.tfText)
                        if !config.isEmpty {
                            Text(factoryJSONText(.object(config))).tfText(.meta).foregroundStyle(Color.tfSub)
                        }
                    }
                    if let error { TFErrorBanner(error, variant: .block) }
                }
                .padding(TFSpacing.screenHorizontal)
            }
            .tfScreenBackground()
            .navigationTitle("Узел")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Сохранить") { Task { await save() } }
                            .disabled(saving)
                            .accessibilityIdentifier("factory.node.save.\(nodeKey)")
                    }
                }
            }
        }
        .confirmationDialog("Удалить узел?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { Task { await remove() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Узел исчезнет из графа шаблона вместе со связями.")
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if let failure = await onSave(title, kind, config) { error = failure } else { dismiss() }
    }

    private func remove() async {
        saving = true
        defer { saving = false }
        if let failure = await onRemove() { error = failure } else { dismiss() }
    }
}

/// Шторка добавления узла по плюсу полотна: вид, название, конфиг под вид.
/// Добавление узла по плюсу полотна: сначала выбор вида узла списком
/// с описанием, что делает каждый вид, затем редактор выбранного вида.
struct FactoryAddNodeSheet: View {
    let preset: CoordinationBoard.StepPreset
    let existingKeys: Set<String>
    var afterTitles: [String] = []
    var beforeTitles: [String] = []
    let onSave: (_ key: String, _ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var autoTitle = ""
    @State private var kind: FactoryNodeKind?
    @State private var config: [String: JSONValue] = [:]
    @State private var saving = false
    @State private var error: String?
    @FocusState private var titleFocused: Bool

    private var placeText: String {
        if kind == .trigger { return "В конец графа: у триггера нет входящей связи" }
        func titles(_ keys: [String], _ labels: [String]) -> String {
            keys.enumerated().map { index, key in
                labels.indices.contains(index) ? labels[index] : key
            }.joined(separator: ", ")
        }
        var parts: [String] = []
        if !preset.after.isEmpty { parts.append("после: \(titles(preset.after, afterTitles))") }
        if !preset.before.isEmpty { parts.append("перед: \(titles(preset.before, beforeTitles))") }
        return parts.isEmpty ? "В конец графа" : "Вставить \(parts.joined(separator: ", "))"
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(placeText).tfText(.meta).foregroundStyle(Color.tfSub)
            ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                TFListRow(
                    icon: candidate.symbol,
                    iconTint: .tfSub,
                    content: AnyView(
                        VStack(alignment: .leading, spacing: 2) {
                            Text(candidate.title).tfText(.body).foregroundStyle(Color.tfText)
                            Text(candidate.nodeDescription)
                                .tfText(.caption)
                                .foregroundStyle(Color.tfSub)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    ),
                    chevron: .shown
                ) {
                    kind = candidate
                    if title.isEmpty || title == autoTitle {
                        title = candidate.title
                        autoTitle = candidate.title
                    }
                }
                .background(Color.tfCard2, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .accessibilityIdentifier("factory.add.kindpick.\(candidate.rawValue)")
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: TFSpacing.sm) {
                    if let selectedKind = kind {
                        Text(placeText).tfText(.meta).foregroundStyle(Color.tfSub)
                        TextField("Название узла", text: $title)
                            .tfText(.body)
                            .foregroundStyle(Color.tfText)
                            .focused($titleFocused)
                            .onChange(of: titleFocused) { _, focused in
                                if focused && title == autoTitle { title = "" }
                            }
                            .padding(TFSpacing.sm)
                            .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                            .accessibilityIdentifier("factory.add.title")
                        HStack(spacing: TFSpacing.sm) {
                            Image(systemName: selectedKind.symbol).foregroundStyle(Color.tfSub)
                            Menu {
                                ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                                    Button(candidate.title) {
                                        if title.isEmpty || title == selectedKind.title || title == autoTitle {
                                            title = candidate.title
                                            autoTitle = candidate.title
                                        }
                                        kind = candidate
                                    }
                                }
                            } label: {
                                Text("Вид: \(selectedKind.title)").tfText(.meta).foregroundStyle(Color.tfText)
                            }
                            .accessibilityIdentifier("factory.add.kind")
                            Spacer()
                            Button("Выбрать другой вид") { kind = nil }
                                .tfText(.meta)
                                .foregroundStyle(Color.tfText)
                        }
                        Text(selectedKind.nodeDescription).tfText(.caption).foregroundStyle(Color.tfSub)
                        FactoryConfigFields(config: $config, nodeKey: "new", kind: selectedKind)
                    } else {
                        kindPicker
                    }
                    if let error { TFErrorBanner(error, variant: .block) }
                }
                .padding(TFSpacing.screenHorizontal)
            }
            .tfScreenBackground()
            .navigationTitle(kind == nil ? "Узел какого вида?" : "Новый узел")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                if kind != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Добавить") { Task { await save() } }
                            .disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("factory.add.save")
                    }
                }
            }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        var number = max(1, existingKeys.count)
        var key = "node_\(number)"
        while existingKeys.contains(key) {
            number += 1
            key = "node_\(number)"
        }
        guard let kind else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let failure = await onSave(key, trimmedTitle, kind, config) { error = failure } else { dismiss() }
    }
}

/// Редактор JSON без системных «умных» кавычек и тире: обычный TextEditor
/// превращает " в “”, и схема, набранная с клавиатуры, не проходит разбор.
struct FactoryJSONEditor: UIViewRepresentable {
    @Binding var text: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = UIColor(Color.tfText)
        view.font = UIFont.preferredFont(forTextStyle: .footnote)
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.spellCheckingType = .no
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.textContainerInset = UIEdgeInsets(top: 8, left: 6, bottom: 8, right: 6)
        view.accessibilityIdentifier = "factory.import.text"
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text { uiView.text = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        let parent: FactoryJSONEditor

        init(_ parent: FactoryJSONEditor) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }
    }
}

/// Импорт JSON-схемы шаблона.
struct FactoryImportSheet: View {
    let onImport: (_ text: String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                Text("Вставьте JSON шаблона: slug, name, nodes с kind, edges. Поле version можно не указывать — существующий slug получит следующую версию. Сервер проверит граф и опубликует его.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                FactoryJSONEditor(text: $text)
                    .frame(minHeight: 220)
                    .padding(TFSpacing.xs)
                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                if let error { TFErrorBanner(error, variant: .block) }
            }
            .padding(TFSpacing.screenHorizontal)
            .tfScreenBackground()
            .navigationTitle("Импорт схемы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Импортировать") { Task { await submit() } }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("factory.import.submit")
                }
            }
        }
    }

    private func submit() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let failure = await onImport(trimmed) { error = failure } else { dismiss() }
    }
}
