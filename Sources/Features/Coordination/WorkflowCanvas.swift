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
    /// Запуск процесса: одна кнопка play/stop в сгруппированном хроме.
    var runActive: Bool = false
    var canStartRun: Bool = false
    var onToggleRun: (() -> Void)? = nil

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

    /// Логическая карточка чуть больше нарисованной, а зазоры шире прежних:
    /// при «по размеру» (около 30%) узлы и плюсы перестают слипаться в пятно.
    private var metrics: CoordinationBoard.Metrics {
        CoordinationBoard.Metrics(cardWidth: cardWidth + TFSpacing.md,
                                  cardHeight: cardHeight + TFSpacing.sm,
                                  columnGap: TFSpacing.lg,
                                  levelGap: 56,
                                  plusSize: TFHitTarget.min)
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
                // Сетка живёт на всём видимом полотне и едет вместе с ним:
                // точки привязаны к мировым координатам через pan и zoom.
                // Внутри слоя содержимого её быть не должно — иначе на краю
                // виден обрезанный прямоугольник сетки.
                WorkflowGridBackground(scale: zoom, offset: pan)
                    .frame(width: viewport.width, height: viewport.height)
                canvas(levels: levels, links: links, layout: layout)
                    .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .offset(x: pan.width, y: pan.height)
                if editable {
                    pluses(levels: levels, links: links, layout: layout, zoom: zoom, pan: pan)
                }
                // Блок вертикальный и стоит сбоку. Нижний отступ оставляет
                // место кнопке разворота в углу превью, чтобы они не наезжали.
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    zoomControls(viewport: viewport, contentSize: layout.size)
                    Spacer(minLength: 0)
                }
                .padding(.bottom, TFHitTarget.min + TFSpacing.xs)
                .padding(.trailing, TFSpacing.sm)
                .frame(width: viewport.width, height: viewport.height, alignment: .trailing)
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
                              horizontalInset: fitHorizontalInset, bottomInset: fitBottomInset,
                              trailingInset: chromeTrailingInset)
    }

    /// Правое поле под вертикальный хром: кнопки 44, отступ хрома 8 и зазор
    /// до содержимого 8. Без него при «по размеру» правый столбец узлов и
    /// плюсы оказывались под кнопками.
    private var chromeTrailingInset: CGFloat {
        TFGraph.hitTarget + TFSpacing.sm * 2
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

    /// Панель управления в духе n8n: минус, процент, плюс, «по размеру»
    /// и единственная кнопка запуска play/stop.
    private func zoomControls(viewport: CGSize, contentSize: CGSize) -> some View {
        WorkflowZoomChrome(
            zoom: zoom,
            onZoomOut: { changeZoom(1 / TFGraph.zoomStep, viewport: viewport) },
            onZoomIn: { changeZoom(TFGraph.zoomStep, viewport: viewport) },
            onFit: { applyFit(size: contentSize, viewport: viewport, animated: true) },
            runActive: runActive,
            canStartRun: canStartRun,
            onToggleRun: onToggleRun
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
                plus(label: "Вставить этап между", zoom: zoom) {
                    onAdd(CoordinationBoard.insert(between: link.from, and: link.to))
                }
                .position(screenPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2, zoom: zoom, pan: pan))
            }
        }
        ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
            if index < layout.besidePlus.count {
                plus(label: "Добавить параллельный этап", zoom: zoom) {
                    onAdd(CoordinationBoard.beside(level: level, order: order, edges: edges, pending: pending))
                }
                .position(screenPoint(layout.besidePlus[index], zoom: zoom, pan: pan))
            }
        }
        if let end = layout.endPlus {
            plus(label: "Добавить этап в конец", zoom: zoom) {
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

    /// Плюс остаётся тап-зоной 44×44, но его видимый кружок и глиф
    /// уменьшаются вместе с полотном: при «по размеру» кнопка не наезжает
    /// на узлы, хотя нажать в неё по-прежнему легко.
    private func plus(label: String, zoom: CGFloat, action: @escaping () -> Void) -> some View {
        let circle = max(18, min(28, 28 * zoom))
        let glyph = max(11, min(14, 14 * zoom))
        return Button(action: action) {
            Image(systemName: "plus")
                .tfTypeFont(size: glyph, weight: .semibold)
                .foregroundStyle(Color.tfText)
                .frame(width: circle, height: circle)
                .background(Color.tfCard2, in: Circle())
                .overlay { Circle().strokeBorder(Color.tfDim.opacity(0.45), lineWidth: 1) }
                .frame(width: TFHitTarget.min, height: TFHitTarget.min)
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
///
/// Подписи, примеры и пояснения берутся из одной таблицы `WorkflowFieldHelp`.
/// У каждого поля есть знак вопроса: на iPad он открывает поповер, на iPhone —
/// шторку с ответом, что вписать, на что это влияет и как работает узел.
/// Подсказка не живёт в placeholder: placeholder исчезает с первым символом,
/// а пояснение нужно и когда поле уже заполнено (владелец 20.12.2026).
struct FactoryConfigFields: View {
    @Binding var config: [String: JSONValue]
    let nodeKey: String
    let kind: FactoryNodeKind

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            fields
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch kind {
        case .trigger:
            field(key: "event", label: "Событие")
            field(key: "events", label: "События", isList: true)
        case .context:
            field(key: "sources", label: "Источники контекста", isList: true)
        case .script:
            field(key: "builtin", label: "Встроенный скрипт")
            field(key: "command", label: "Команда", isList: true)
        case .wait:
            field(key: "seconds", label: "Секунды паузы", isNumber: true)
            field(key: "until", label: "Ждать до")
        case .loop:
            field(key: "builtin", label: "Скрипт цикла")
            field(key: "max_iterations", label: "Максимум итераций", isNumber: true)
            operatorMenu(label: "Условие повтора")
            // Значение нужно тем же операторам, что и у условия: без поля
            // «равно», «содержит» и «больше» проверять не с чем, а подсказка
            // обещала блок «Значение».
            if conditionNeedsValue {
                field(key: "expected", label: "Значение")
            }
            field(key: "path", label: "Поле результата")
            field(key: "top_key", label: "Ключ итога")
        case .condition:
            field(key: "path", label: "Поле результата")
            operatorMenu(label: "Условие")
            if conditionNeedsValue {
                field(key: "expected", label: "Значение")
            }
            field(key: "source", label: "Источник")
            field(key: "true_key", label: "Ветка «да»")
            field(key: "false_key", label: "Ветка «нет»")
        case .skill:
            field(key: "skill_id", label: "Навык")
            field(key: "prompt", label: "Запрос навыку")
            field(key: "tool_preset", label: "Набор инструментов")
        case .worker:
            field(key: "skill_id", label: "Навык")
            field(key: "instruction", label: "Инструкция")
            field(key: "prompt", label: "Запрос")
            field(key: "tool_preset", label: "Набор инструментов")
        case .text:
            field(key: "text", label: "Текст")
            field(key: "from_input", label: "Входное поле")
            field(key: "format", label: "Формат результата")
        case .merge:
            field(key: "include", label: "Ветки", isList: true)
            mergeModeMenu
        case .attachment:
            field(key: "paths", label: "Пути к файлам", isList: true)
            field(key: "attachment_ids", label: "ID вложений", isList: true)
            boolMenu(key: "include_task_attachments", label: "Вложения задачи",
                     onText: "Да", offText: "Нет")
        }
    }

    // MARK: Поля и меню

    /// Строка поля: подпись, контрол и «?» рядом с контролом.
    /// Высота строки не растёт: тап-зона «?» совпадает с высотой поля.
    private func fieldRow<Control: View>(label: String, key: String,
                                         @ViewBuilder control: () -> Control) -> some View {
        let entry = WorkflowFieldHelp.entry(key, kind: kind)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(label)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            HStack(spacing: TFSpacing.xs) {
                control()
                if let entry {
                    WorkflowFieldHelpButton(entry: entry)
                }
            }
        }
    }

    /// Общее меню-контрол для оператора, режима слияния и переключателя:
    /// текущее значение слева, список по тапу, «?» справа.
    private func menuRow<Items: View, Current: View>(label: String, key: String,
                                                     @ViewBuilder items: () -> Items,
                                                     @ViewBuilder current: () -> Current) -> some View {
        fieldRow(label: label, key: key) {
            Menu {
                items()
            } label: {
                HStack(spacing: TFSpacing.xs) {
                    current()
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                    Image(systemName: "chevron.up.chevron.down")
                        .tfTypeFont(size: 10, weight: .semibold)
                        .foregroundStyle(Color.tfDim)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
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
        menuRow(label: label, key: "op") {
            ForEach(Self.conditionOperators, id: \.raw) { entry in
                Button(entry.label) { config["op"] = .string(entry.raw) }
            }
        } current: {
            Text(Self.conditionOperators.first(where: { $0.raw == conditionOp })?.label ?? conditionOp)
        }
    }

    private var mergeMode: String {
        if case .string(let value) = config["mode"] { return value }
        return "all"
    }

    private var mergeModeMenu: some View {
        menuRow(label: "Режим слияния", key: "mode") {
            Button("Все ветки") { config["mode"] = .string("all") }
            Button("Любая ветка") { config["mode"] = .string("any") }
        } current: {
            Text(mergeMode == "any" ? "Любая ветка" : "Все ветки")
        }
    }

    private func boolMenu(key: String, label: String, onText: String, offText: String) -> some View {
        let current: Bool = {
            if case .bool(let value) = config[key] { return value }
            return false
        }()
        return menuRow(label: label, key: key) {
            Button(onText) { config[key] = .bool(true) }
            Button(offText) { config[key] = .bool(false) }
        } current: {
            Text(current ? onText : offText)
        }
    }

    private func field(key: String, label: String,
                       isNumber: Bool = false, isList: Bool = false) -> some View {
        let entry = WorkflowFieldHelp.entry(key, kind: kind)
        return fieldRow(label: label, key: key) {
            TextField(entry?.placeholder ?? label,
                      text: binding(key: key, isNumber: isNumber, isList: isList))
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .padding(TFSpacing.sm)
                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .accessibilityLabel(label)
                .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
        }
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

/// Человеческое представление результата узла: вместо JSON-простыни —
/// короткий итог и плоский список полей. Одна строка на значение, вложенность
/// показывается отступом, длинные тексты переносятся, а не обрезаются.
struct FactoryOutputRow: Identifiable {
    let id: String
    let label: String
    let value: String
    let depth: Int
    var isLong: Bool { value.count > 80 || value.contains("\n") }
}

enum FactoryOutput {
    /// Сколько строк показываем, прежде чем свернуть остаток.
    static let rowLimit = 80

    /// Короткий итог для шапки результата.
    static func summary(_ value: JSONValue) -> String {
        switch value {
        case .object(let dict):
            for key in ["summary", "message", "status", "error", "result", "text", "output"] {
                if let item = dict[key], let text = plain(item), !text.isEmpty { return clipped(text, 240) }
            }
            return dict.isEmpty ? "Пустой результат" : "Полей: \(dict.count)"
        case .array(let items):
            return "Элементов: \(items.count)"
        case .null:
            return "Результата нет"
        default:
            return clipped(plain(value) ?? "Результат", 240)
        }
    }

    /// Плоский список полей: объекты и массивы разворачиваются, скаляры
    /// остаются одной строкой.
    static func rows(_ value: JSONValue) -> [FactoryOutputRow] {
        var result: [FactoryOutputRow] = []
        var hidden = 0
        func add(_ item: JSONValue, label: String, path: String, depth: Int) {
            guard result.count < rowLimit else { hidden += 1; return }
            switch item {
            case .object(let dict):
                let meaningful = dict.filter { !isEmptyValue($0.value) }.sorted { $0.key < $1.key }
                if meaningful.isEmpty {
                    result.append(FactoryOutputRow(id: path, label: title(label), value: "—", depth: depth))
                    return
                }
                for (key, nested) in meaningful {
                    add(nested, label: human(key), path: "\(path).\(key)", depth: label.isEmpty ? depth : depth + 1)
                }
            case .array(let items):
                if items.isEmpty {
                    result.append(FactoryOutputRow(id: path, label: title(label), value: "—", depth: depth))
                } else if items.allSatisfy(isScalar) {
                    let text = items.compactMap(plain).joined(separator: ", ")
                    result.append(FactoryOutputRow(id: path, label: title(label), value: text, depth: depth))
                } else {
                    for (index, nested) in items.enumerated() {
                        add(nested, label: "\(title(label)) \(index + 1)", path: "\(path)[\(index)]", depth: depth)
                    }
                }
            case .string(let text) where text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty:
                result.append(FactoryOutputRow(id: path, label: title(label), value: "Пусто", depth: depth))
            case .null:
                result.append(FactoryOutputRow(id: path, label: title(label), value: "—", depth: depth))
            default:
                result.append(FactoryOutputRow(id: path, label: title(label), value: plain(item) ?? "—", depth: depth))
            }
        }
        add(value, label: "", path: "root", depth: 0)
        if hidden > 0 {
            result.append(FactoryOutputRow(id: "hidden", label: "Остальное", value: "Ещё \(hidden)", depth: 0))
        }
        return result
    }

    /// Человеческое имя технического ключа. Известные поля переведены,
    /// незнакомые остаются читаемыми: `my_field` → «My field».
    static func human(_ key: String) -> String {
        if let known = names[key] { return known }
        let spaced = key.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    private static let names: [String: String] = [
        "status": "Статус", "error": "Ошибка", "message": "Сообщение", "summary": "Итог",
        "result": "Результат", "output": "Результат", "text": "Текст", "title": "Название",
        "path": "Путь", "command": "Команда", "stdout": "Вывод", "stderr": "Ошибки",
        "exit_code": "Код завершения", "duration_ms": "Длительность, мс", "tokens": "Токены",
        "model": "Модель", "artifacts": "Артефакты", "items": "Элементы", "count": "Количество",
        "ok": "Успех", "reason": "Причина", "source": "Источник", "target": "Цель",
        "from": "Откуда", "to": "Куда", "when": "Условие", "branch": "Ветка",
        "iterations": "Итерации", "condition": "Условие", "value": "Значение",
        "created_at": "Создано", "updated_at": "Обновлено", "node_key": "Узел",
        "run_id": "Запуск", "output_contract": "Контракт результата", "config": "Настройки",
    ]

    private static func title(_ label: String) -> String { label.isEmpty ? "Значение" : label }

    private static func isScalar(_ value: JSONValue) -> Bool {
        if case .object = value { return false }
        if case .array = value { return false }
        return true
    }

    private static func isEmptyValue(_ value: JSONValue) -> Bool {
        switch value {
        case .null: return true
        case .string(let text): return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .object(let dict): return dict.isEmpty
        case .array(let items): return items.isEmpty
        default: return false
        }
    }

    private static func plain(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): return text
        case .number(let number):
            if number.rounded() == number, abs(number) < 9e15 { return String(Int(number)) }
            return number.formatted(.number.precision(.fractionLength(0...2)))
        case .bool(let flag): return flag ? "Да" : "Нет"
        case .null: return "—"
        case .object, .array: return nil
        }
    }

    private static func clipped(_ text: String, _ limit: Int) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > limit ? String(clean.prefix(limit)) + "…" : clean
    }
}

/// Одна строка результата: обычная пара «подпись — значение» или
/// вертикальный блок для длинного текста, чтобы он переносился целиком.
struct FactoryOutputRowView: View {
    let row: FactoryOutputRow

    var body: some View {
        Group {
            if row.isLong {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    label
                    Text(row.value)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            } else {
                LabeledContent {
                    Text(row.value)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                        .multilineTextAlignment(.trailing)
                } label: {
                    label
                }
            }
        }
        .padding(.leading, CGFloat(row.depth) * TFSpacing.md)
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(row.label)
            .tfText(.action)
            .foregroundStyle(Color.tfSub)
    }
}

/// Шторка узла графа: вид и конфиг правятся для владельца, статус попытки
/// и артефакты показываются из снимка запуска. Всё на системной шторке
/// и `Form`: шапка с названием и «Закрыть»/«Сохранить», секции полей.
struct FactoryNodeSheet: View {
    let nodeKey: String
    /// Сырой статус попытки (`running`, `blocked`, …): по нему общая палитра
    /// `WorkflowStatusStyle` даёт цвет, одинаковый с узлом на полотне.
    let status: String?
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
         status: String?, statusLabel: String?, statusError: String?, output: JSONValue?,
         artifacts: [ApiFactoryArtifact], editable: Bool,
         onSave: @escaping (_ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?,
         onRemove: @escaping () async -> String?) {
        self.nodeKey = nodeKey
        self.status = status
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
        WorkflowInspectorSheet(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Узел" : title,
            kind: kind,
            statusText: statusLabel,
            statusTint: runStatusTint,
            onClose: { dismiss() },
            primaryActionTitle: editable ? "Сохранить" : nil,
            primaryAction: editable ? { Task { await save() } } : nil,
            primaryActionDisabled: saving,
            primaryActionIdentifier: "factory.node.save.\(nodeKey)"
        ) {
            if editable { editSections } else { readOnlySections }
            runSection
            outputSection
            artifactsSection
            readOnlyConfigSection
            if let error {
                Section { TFErrorBanner(error, variant: .block) }
            }
            if editable { removeSection }
        }
        .confirmationDialog("Удалить узел?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { Task { await remove() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Узел исчезнет из графа шаблона вместе со связями.")
        }
    }

    // MARK: Секции

    @ViewBuilder
    private var editSections: some View {
        Section("Узел") {
            WorkflowLabeledField(label: "Название узла",
                                 entry: WorkflowFieldHelp.entry("title", kind: kind)) {
                TextField("Например: Проверить отчёт", text: $title)
                    .tfText(.body)
                    .foregroundStyle(Color.tfText)
                    .accessibilityIdentifier("factory.node.title.\(nodeKey)")
            }
            WorkflowLabeledField(label: "Вид",
                                 entry: WorkflowFieldHelp.nodeEntry(kind)) {
                Picker("Вид", selection: $kind) {
                    ForEach(FactoryNodeKind.allCases, id: \.self) { candidate in
                        Label(candidate.title, systemImage: candidate.symbol).tag(candidate)
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("factory.node.kind.\(nodeKey)")
            }
        }
        Section("Параметры") {
            FactoryConfigFields(config: $config, nodeKey: nodeKey, kind: kind)
        }
    }

    @ViewBuilder
    private var readOnlySections: some View {
        // Описание вида уже в шапке шторки — здесь только сам вид, без повтора.
        Section("Узел") {
            LabeledContent("Вид", value: kind.title)
        }
    }

    @ViewBuilder
    private var runSection: some View {
        if statusLabel != nil || statusError != nil {
            Section("Выполнение") {
                if let statusLabel {
                    LabeledContent("Статус") {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(runStatusTint)
                                .frame(width: 8, height: 8)
                            Text(statusLabel)
                                .tfText(.meta)
                                .foregroundStyle(runStatusTint)
                        }
                    }
                }
                if let statusError, !statusError.isEmpty {
                    TFErrorBanner(statusError, variant: .block)
                }
            }
        }
    }

    @ViewBuilder
    private var outputSection: some View {
        if let output {
            let rows = FactoryOutput.rows(output)
            Section("Результат") {
                LabeledContent("Итог") {
                    Text(FactoryOutput.summary(output))
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .multilineTextAlignment(.trailing)
                }
                ForEach(rows) { row in
                    FactoryOutputRowView(row: row)
                }
            }
        }
    }

    @ViewBuilder
    private var artifactsSection: some View {
        if !artifacts.isEmpty {
            Section("Артефакты") {
                ForEach(artifacts) { artifact in
                    LabeledContent(artifact.artifactKey) {
                        Text(artifact.summary)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfText)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var readOnlyConfigSection: some View {
        if !editable, !config.isEmpty {
            let rows = FactoryOutput.rows(.object(config))
            Section("Настройки узла") {
                ForEach(rows) { row in
                    FactoryOutputRowView(row: row)
                }
            }
        }
    }

    private var removeSection: some View {
        Section {
            Button("Удалить узел", role: .destructive) { confirmRemove = true }
                .accessibilityIdentifier("factory.node.remove.\(nodeKey)")
        }
    }

    private var runStatusTint: Color {
        guard let status else { return .tfSub }
        return WorkflowStatusStyle(status).tint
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
                        WorkflowLabeledField(label: "Название узла",
                                             entry: WorkflowFieldHelp.entry("title", kind: selectedKind)) {
                            TextField("Например: Проверить отчёт", text: $title)
                                .tfText(.body)
                                .foregroundStyle(Color.tfText)
                                .focused($titleFocused)
                                .onChange(of: titleFocused) { _, focused in
                                    if focused && title == autoTitle { title = "" }
                                }
                                .padding(TFSpacing.sm)
                                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                                .accessibilityIdentifier("factory.add.title")
                        }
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
                            WorkflowFieldHelpButton(entry: WorkflowFieldHelp.nodeEntry(selectedKind))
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
        .tint(Color.tfText)
        .presentationBackground(Color.tfSheetBackground)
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
        .tint(Color.tfText)
        .presentationBackground(Color.tfSheetBackground)
    }

    private func submit() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let failure = await onImport(trimmed) { error = failure } else { dismiss() }
    }
}
