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
    /// Запуск процесса: отдельная плашка рядом с масштабом.
    /// Закрытия передаются по отдельности: подтверждение «стоп» не должно
    /// запускать новый процесс, если старый завершился за время вопроса.
    var runActive: Bool = false
    var canStartRun: Bool = false
    var onStartRun: (() -> Void)? = nil
    var onStopRun: (() -> Void)? = nil
    /// Хром масштаба строкой снизу (превью карточки) вместо блока справа.
    var horizontalChrome: Bool = false
    /// Действие VoiceOver «Соединить» на узле: открывает форму связей с
    /// подставленным источником. Без него жест перетаскивания остаётся
    /// единственным способом, а он VoiceOver недоступен.

    @ScaledMetric(relativeTo: .body) private var cardHeight: CGFloat = TFGraph.compactSize.height
    @ScaledMetric(relativeTo: .body) private var cardWidth: CGFloat = TFGraph.compactSize.width
    /// Выбранный узел: первый тап только выделяет его и подсвечивает связи,
    /// второй по тому же узлу открывает шторку.
    @State private var selectedKey = ""
    @State private var dragStart: CGSize?
    @State private var pinchStart: (zoom: CGFloat, pan: CGSize)?
    @State private var fitKey: String?
    /// «По размеру» при первой загрузке графа — один раз. Дальше полотно
    /// не перефиттится от каждой правки (как в n8n: вид двигает владелец,
    /// кнопка «По размеру» возвращает вручную), иначе граф прыгает.
    @State private var didFitContent = false
    /// Долгое нажатие на пустом месте: пока только добавление этапа.
    @State private var showCanvasMenu = false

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
                // Хром масштаба: блок справа или строка снизу. Запуск — своей
                // плашкой рядом, масштаб остаётся безопасным.
                chrome(viewport: viewport, contentSize: layout.size)
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(magnifyGesture(in: viewport))
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.6).onEnded { _ in
                if editable { showCanvasMenu = true }
            })
            .confirmationDialog("Полотно", isPresented: $showCanvasMenu, titleVisibility: .hidden) {
                Button("Добавить этап") {
                    onAdd(CoordinationBoard.atEnd(slots: nodes.map(\.key), edges: edges))
                }
                Button("Отмена", role: .cancel) {}
            }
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Граф, \(WorkflowStatusStyle.nodesText(nodes.count))")
        .accessibilityIdentifier("coord.board")
    }

    private func currentFit(size: CGSize, viewport: CGSize) -> CoordinationBoard.Fit {
        CoordinationBoard.fit(size: size, viewport: viewport, topInset: fitTopInset,
                              horizontalInset: fitHorizontalInset,
                              bottomInset: fitBottomInset + chromeBottomInset,
                              trailingInset: chromeTrailingInset)
    }

    /// Правое поле под вертикальный хром: кнопки 44, отступ хрома 8 и зазор
    /// до содержимого 8. Без него при «по размеру» правый столбец узлов и
    /// плюсы оказывались под кнопками.
    private var chromeTrailingInset: CGFloat {
        horizontalChrome ? 0 : TFGraph.hitTarget + TFSpacing.sm * 2
    }

    /// Нижнее поле под горизонтальный хром превью: та же высота кнопки,
    /// чтобы строка масштаба не наезжала на нижний ряд узлов и плюсов.
    private var chromeBottomInset: CGFloat {
        horizontalChrome ? TFGraph.hitTarget + TFSpacing.sm * 2 : 0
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
        if from == selectedKey || to == selectedKey { return .selected }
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

    /// Хром масштаба (и запуска в вертикальном блоке). В превью карточки
    /// строка стоит снизу слева, чтобы не спорить с кнопкой разворота
    /// в правом нижнем углу; в полном экране и редакторе — блок справа.
    @ViewBuilder
    private func chrome(viewport: CGSize, contentSize: CGSize) -> some View {
        if horizontalChrome {
            HStack(spacing: TFSpacing.sm) {
                zoomControls(viewport: viewport, contentSize: contentSize)
                Spacer(minLength: 0)
            }
            .padding(.leading, TFSpacing.sm)
            .padding(.bottom, TFSpacing.sm)
            .frame(width: viewport.width, height: viewport.height, alignment: .bottomLeading)
        } else {
            VStack(spacing: TFSpacing.sm) {
                Spacer(minLength: 0)
                zoomControls(viewport: viewport, contentSize: contentSize)
                if let onStartRun, let onStopRun {
                    WorkflowRunControl(
                        runActive: runActive,
                        canStart: canStartRun,
                        onStart: onStartRun,
                        onStop: onStopRun
                    )
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, TFHitTarget.min + TFSpacing.xs)
            .padding(.trailing, TFSpacing.sm)
            .frame(width: viewport.width, height: viewport.height, alignment: .trailing)
        }
    }

    /// Панель управления в духе n8n: минус, процент, плюс и «по размеру».
    private func zoomControls(viewport: CGSize, contentSize: CGSize) -> some View {
        WorkflowZoomChrome(
            zoom: zoom,
            onZoomOut: { changeZoom(1 / TFGraph.zoomStep, viewport: viewport) },
            onZoomIn: { changeZoom(TFGraph.zoomStep, viewport: viewport) },
            onFit: { applyFit(size: contentSize, viewport: viewport, animated: true) },
            axis: horizontalChrome ? .horizontal : .vertical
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
        Button {
            if !selectedKey.isEmpty && selectedKey == node.key {
                onSelect(node.key)
            } else {
                selectedKey = node.key
            }
        } label: {
            WorkflowNodeCard(title: node.title, kind: node.kind, status: node.status,
                             selected: selectedKey == node.key,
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
/// Подсказка не живёт в placeholder: placeholder исчезает с первым символом,
/// а пояснение нужно и когда поле уже заполнено (владелец 20.12.2026).
/// Один «?» стоит в заголовке блока узла и рассказывает про сам вид; у полей
/// «?» остаётся только там, где формат не очевиден (имя события, дата, путь,
/// ключ, список). Раскрытое пояснение показывается на месте, а форма
/// прокручивается к нему (владелец 20.12.2026).
struct FactoryConfigFields: View {
    @Binding var config: [String: JSONValue]
    let nodeKey: String
    let kind: FactoryNodeKind
    var showsKindHeading = true
    @State private var workerRoles: [RoleProfile]?
    @State private var workerModels: [RuntimeModel]?
    @State private var workerCatalogFailed = false
    @State private var loadingWorkerCatalog = false
    @State private var promptSnippets: [PromptSnippet]?
    @State private var promptSnippetsFailed = false
    @State private var loadingPromptSnippets = false
    @State private var nodeHelpOpen = false
    @State private var contextFilesDraft: String?
    @State private var triggerResources: [String: [String]] = [:]
    @State private var loadingTriggerResources = false
    @State private var openTriggerMenu: String?
    @State private var openFieldHelp: String?

    private var triggerChoice: WorkflowConfigInput.TriggerChoice {
        WorkflowConfigInput.triggerChoice(scalar("event"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TFSpacing.md) {
            if showsKindHeading {
                HStack(spacing: TFSpacing.xs) {
                    Text(kind.title)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                        .lineLimit(1)
                    WorkflowFieldHelpButton(entry: WorkflowFieldHelp.nodeEntry(kind),
                                             presented: $nodeHelpOpen)
                    Spacer(minLength: 0)
                }
                if nodeHelpOpen {
                    WorkflowFieldHelpContent(entry: WorkflowFieldHelp.nodeEntry(kind))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            fields
        }
        .task(id: kind) {
            if kind == .worker, workerRoles == nil || workerModels == nil { await loadWorkerCatalog() }
            if (kind == .skill || kind == .worker), promptSnippets == nil { await loadPromptSnippets() }
        }
        .task(id: triggerChoice.raw) {
            if kind == .trigger { await loadTriggerResources(for: triggerChoice.raw) }
        }
    }

    /// Реальные списки для выбранного запуска: webhook-подписки, аккаунты
    /// Composio, почтовые аккаунты и календари. Выдуманных подключений нет.
    private func loadTriggerResources(for raw: String) async {
        let resources = Set(WorkflowConfigInput.triggerFields(for: raw).compactMap(\.resource))
        guard !resources.isEmpty else {
            triggerResources = [:]
            return
        }
        loadingTriggerResources = true
        defer { loadingTriggerResources = false }
        let api = APIClient()
        var loaded: [String: [String]] = [:]
        for resource in resources {
            switch resource {
            case "webhooks":
                loaded[resource] = (try? await api.webhooks())?
                    .filter(\.enabled).map(\.name) ?? []
            case "google_calendars":
                loaded[resource] = (try? await api.googleCalendars())?.map(\.summary) ?? []
            case "google_account":
                loaded[resource] = (try? await api.integrationsStatus()).flatMap { $0.google.email }.map { [$0] } ?? []
            case "mail_accounts":
                loaded[resource] = (try? await api.mailAccounts().items)?
                    .filter(\.connected).map(\.title) ?? []
            default:
                if resource.hasPrefix("composio:") {
                    let toolkit = String(resource.dropFirst("composio:".count))
                    loaded[resource] = (try? await api.composioAccounts(toolkit: toolkit))?
                        .filter { $0.status == "ACTIVE" }
                        .map { $0.alias ?? $0.address ?? $0.id } ?? []
                }
            }
        }
        guard !Task.isCancelled else { return }
        triggerResources = loaded
    }

    private func loadWorkerCatalog() async {
        guard !loadingWorkerCatalog else { return }
        loadingWorkerCatalog = true
        workerCatalogFailed = false
        defer { loadingWorkerCatalog = false }
        let api = APIClient()
        async let roles = try? api.rolesList()
        async let models = try? api.runtimeModels()
        let (roleResult, modelResult) = await (roles, models)
        guard !Task.isCancelled else { return }
        if let roleResult {
            workerRoles = roleResult.filter { $0.enabled != false }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        if let modelResult {
            var seen = Set<String>()
            workerModels = modelResult.filter { $0.isSelectable && seen.insert($0.routeRef).inserted }
                .sorted {
                    if $0.provider != $1.provider { return $0.provider < $1.provider }
                    return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                }
        }
        workerCatalogFailed = roleResult == nil || modelResult == nil
    }

    private func loadPromptSnippets() async {
        guard !loadingPromptSnippets else { return }
        loadingPromptSnippets = true
        promptSnippetsFailed = false
        defer { loadingPromptSnippets = false }
        let api = APIClient()
        do {
            promptSnippets = try await api.promptSnippets()
                .sorted { $0.sortOrder < $1.sortOrder }
        } catch {
            if !Task.isCancelled { promptSnippetsFailed = true }
        }
    }

    private func scalar(_ key: String) -> String? {
        guard case .string(let value) = config[key] else { return nil }
        return value.isEmpty ? nil : value
    }

    private var externalWorker: Bool {
        let lane = scalar("lane")?.lowercased()
        if lane == "acp" { return true }
        if lane == "pi" { return false }
        if scalar("acp_agent_id") != nil { return true }
        if case .object(let policy) = config["model_policy"] {
            for key in ["acp_agent", "acp_agent_id"] {
                if case .string(let value) = policy[key], !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
            }
        }
        return false
    }

    private var workerRoleMenu: some View {
        let selected = scalar("role_key")
        let title = workerRoles?.first { $0.role == selected }?.title ?? scalar("role_title")
        return menuRow(label: "Роль", key: "role_key") {
            Button("Без роли") { config = WorkflowConfigInput.settingWorkerRole(key: nil, title: nil, in: config) }
            ForEach(workerRoles ?? []) { role in
                Button(role.title) {
                    config = WorkflowConfigInput.settingWorkerRole(key: role.role, title: role.title, in: config)
                }
            }
        } current: {
            Text(title ?? (selected == nil ? "Без роли" : "Роль не найдена"))
        }
    }

    private var workerModelMenu: some View {
        let chosen = WorkflowConfigInput.workerModel(config)
        let modelName = workerModels?.first { $0.routeRef == chosen }?.displayName
        let groups = Dictionary(grouping: workerModels ?? [], by: \.provider)
        return menuRow(label: "Модель", key: "model_policy") {
            Button("По умолчанию фабрики") { config = WorkflowConfigInput.settingWorkerModel(nil, in: config) }
            ForEach(groups.keys.sorted(), id: \.self) { provider in
                Menu(provider) {
                    ForEach(groups[provider] ?? [], id: \.routeRef) { model in
                        Button(model.displayName) {
                            config = WorkflowConfigInput.settingWorkerModel(model.routeRef, in: config)
                        }
                    }
                }
            }
        } current: {
            Text(modelName ?? chosen ?? "По умолчанию фабрики")
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch kind {
        case .trigger:
            triggerPicker
            if triggerChoice.raw == "manual" {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    Text("Дополнительно")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfSub)
                    Text("Дополнительных настроек нет.")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfDim)
                        .padding(TFSpacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                }
            }
            ForEach(WorkflowConfigInput.triggerFields(for: triggerChoice.raw), id: \.key) { spec in
                triggerExtraField(spec)
            }
        case .context:
            contextSourceOptions
        case .script:
            fieldPicker(key: "builtin", label: "Встроенный скрипт", options: Self.scriptBuiltins)
            field(key: "command", label: "Команда", isList: true)
        case .wait:
            secondsStepper
            untilPicker
        case .loop:
            fieldPicker(key: "builtin", label: "Скрипт цикла", options: Self.scriptBuiltins)
            field(key: "max_iterations", label: "Максимум итераций", isNumber: true)
            operatorMenu(label: "Когда остановить цикл")
            // Значение нужно тем же операторам, что и у условия: без поля
            // «равно», «содержит» и «больше» проверять не с чем, а подсказка
            // обещала блок «Значение».
            if conditionNeedsValue {
                field(key: "expected", label: "Значение")
            }
            fieldPicker(key: "path", label: "Поле результата", options: Self.conditionPaths)
            field(key: "top_key", label: "Ключ итога")
        case .condition:
            sourceMenu
            fieldPicker(key: "path", label: "Поле", options: Self.conditionPaths)
            operatorMenu(label: "Проверка")
            if conditionNeedsValue {
                field(key: "expected", label: "С чем сравнить")
            }
            DisclosureGroup("Дополнительно") {
                fieldPicker(key: "true_key", label: "Метка результата «Да»", options: [("true", "Да (true)"), ("false", "Нет (false)")])
                fieldPicker(key: "false_key", label: "Метка результата «Нет»", options: [("false", "Нет (false)"), ("true", "Да (true)")])
            }
        case .skill:
            field(key: "skill_id", label: "Какой навык использовать")
            promptTextField(key: "instruction", label: "Что сделать дополнительно")
            DisclosureGroup("Дополнительно") {
                field(key: "tool_preset", label: "Набор инструментов")
            }
        case .worker:
            workerRoleMenu
            if externalWorker {
                field(key: "acp_model", label: "Модель внешнего исполнителя")
            } else {
                workerModelMenu
            }
            if workerCatalogFailed {
                Button("Обновить список ролей и моделей") { Task { await loadWorkerCatalog() } }
            }
            let instructionKey = scalar("prompt") != nil ? "prompt" : "instruction"
            promptTextField(key: instructionKey, label: "Что нужно сделать")
            DisclosureGroup("Инструменты и навык") {
                field(key: "tools", label: "Инструменты шага", isList: true)
                field(key: "tool_preset", label: "Набор инструментов")
                field(key: "skill_id", label: "Навык")
            }
        case .text:
            promptTextField(key: "text", label: "Текст")
            DisclosureGroup("Дополнительно") {
                fieldPicker(key: "from_input", label: "Взять текст из поля результата", options: Self.conditionPaths)
                fieldPicker(key: "format", label: "Формат результата", options: Self.textFormats)
            }
        case .merge:
            mergeModeMenu
            DisclosureGroup("Выбрать результаты шагов") {
                field(key: "include", label: "Имена результатов, которые нужно объединить", isList: true)
            }
        case .attachment:
            boolMenu(key: "include_task_attachments", label: "Использовать вложения задачи",
                     onText: "Да", offText: "Нет")
            DisclosureGroup("Другие файлы") {
                field(key: "paths", label: "Пути к файлам", isList: true)
                field(key: "attachment_ids", label: "ID вложений", isList: true)
            }
        }
    }

    private var contextSourceOptions: some View {
        let sources = WorkflowConfigInput.contextSources(config)
        return VStack(alignment: .leading, spacing: TFSpacing.sm) {
            ForEach(["task", "artifacts", "files"], id: \.self) { source in
                let selected = sources.contains(source)
                HStack {
                    Text(contextSourceTitle(source)).tfText(.body)
                    Spacer(minLength: TFSpacing.sm)
                    TFToggle(isOn: Binding(
                        get: { WorkflowConfigInput.contextSources(config).contains(source) },
                        set: { enabled in
                            var updated = WorkflowConfigInput.contextSources(config).filter { $0 != source }
                            if enabled { updated.append(source) }
                            guard !updated.isEmpty else { return }
                            config["sources"] = .array(updated.map { .string($0) })
                        }
                    ))
                    .accessibilityLabel(contextSourceTitle(source))
                    .disabled(selected && Set(sources).count == 1)
                }
            }
            if sources.contains("files") {
                fieldRow(label: "Файлы из рабочей папки запуска", key: "files") {
                    TextField("Один относительный путь на строку", text: contextFilesBinding, axis: .vertical)
                        .tfText(.body)
                }
            }
        }
    }

    private func contextSourceTitle(_ source: String) -> String {
        switch source {
        case "task": "Данные задачи"
        case "artifacts": "Результаты предыдущих шагов"
        default: "Файлы рабочей папки"
        }
    }

    private var contextFilesBinding: Binding<String> {
        Binding(
            get: {
                if let contextFilesDraft { return contextFilesDraft }
                guard case .object(let include) = config["include"], case .array(let files) = include["files"] else { return "" }
                return files.compactMap { item in
                    if case .string(let path) = item { return path }
                    return nil
                }.joined(separator: "\n")
            },
            set: { text in
                contextFilesDraft = text
                var include: [String: JSONValue] = [:]
                if case .object(let existing) = config["include"] { include = existing }
                let files = text.split(whereSeparator: { $0.isNewline })
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .map(JSONValue.string)
                include["files"] = files.isEmpty ? nil : .array(files)
                config["include"] = include.isEmpty ? nil : .object(include)
            }
        )
    }

    private var sourceMenu: some View {
        let current: String = {
            if case .string(let value) = config["source"] { return value }
            return ""
        }()
        return menuRow(label: "Источник", key: "source") {
            Button("Входные данные") { config["source"] = .string("input") }
            Button("Результаты этапов") { config["source"] = .string("artifacts") }
        } current: {
            Text(current.isEmpty || current == "input" ? "Входные данные" :
                 current == "artifacts" || current.hasPrefix("artifacts.") ? "Результаты этапов" :
             current.hasPrefix("input.") ? "Входные данные" : "Другой источник")
        }
    }

    /// Пауза в секундах: степпер в допустимом диапазоне сервера 0…300.
    private var secondsStepper: some View {
        let seconds: Int = {
            if case .number(let value) = config["seconds"] { return Int(value) }
            return 0
        }()
        return fieldRow(label: "Секунды паузы", key: "seconds") {
            Stepper(value: Binding(
                get: { seconds },
                set: { config["seconds"] = .number(Double($0)) }
            ), in: 0...300) {
                Text("\(seconds) с")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfText)
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).seconds")
        }
    }

    /// «Ждать до»: системный выбор даты и времени вместо строки ISO.
    private var untilPicker: some View {
        let formatter = ISO8601DateFormatter()
        let stored: String = {
            if case .string(let value) = config["until"] { return value }
            return ""
        }()
        let date = formatter.date(from: stored)
        return fieldRow(label: "Ждать до", key: "until") {
            if let date {
                HStack(spacing: TFSpacing.sm) {
                    DatePicker("", selection: Binding(
                        get: { date },
                        set: { config["until"] = .string(formatter.string(from: $0)) }
                    ), displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                    Button("Сбросить") { config["until"] = nil }
                        .tfText(.caption)
                        .foregroundStyle(Color.tfText)
                        .frame(minHeight: TFHitTarget.min)
                }
            } else {
                Button("Задать время") {
                    config["until"] = .string(formatter.string(from: Date()))
                }
                .tfText(.meta)
                .foregroundStyle(Color.tfText)
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
    }

    // MARK: Поля и меню

    /// Строка поля: подпись, контрол и «?» рядом с контролом, но только у полей
    /// с неочевидным форматом. Высота строки не растёт: тап-зона «?» совпадает
    /// с высотой поля.
    private func fieldRow<Control: View>(label: String, key: String,
                                         @ViewBuilder control: () -> Control) -> some View {
        let entry = WorkflowFieldHelp.entry(key, kind: kind)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            Text(label)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            control()
            if let entry, WorkflowFieldHelp.needsInlineHelp(key),
               showsKindHeading || kind != .condition || !["source", "path", "op", "expected"].contains(key) {
                WorkflowFieldHelpDisclosure(entry: entry)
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

    /// Фиксированные варианты полей конфига: выбираются из списка, не вводятся вручную.
    private static let scriptBuiltins: [(raw: String, label: String)] = [
        ("ls", "Список файлов"),
        ("cat", "Содержимое файла"),
        ("grep", "Поиск по тексту"),
        ("git status", "Статус git"),
        ("git diff", "Изменения git"),
    ]

    private static let textFormats: [(raw: String, label: String)] = [
        ("plain", "Обычный текст"),
        ("markdown", "Markdown"),
        ("json", "JSON"),
        ("html", "HTML"),
    ]


    private static let conditionPaths: [(raw: String, label: String)] = [
        ("input", "Входные данные"),
        ("artifacts", "Результаты этапов"),
        ("input.text", "Текст входа"),
        ("input.files", "Файлы входа"),
        ("artifacts.0", "Первый результат"),
    ]

    private var conditionOp: String {
        let value: String?
        if case .string(let configured) = config["op"] { value = configured } else { value = nil }
        return WorkflowConfigInput.conditionOperator(value, isLoop: kind == .loop)
    }

    private var conditionNeedsValue: Bool {
        !["", "exists", "not_exists", "empty", "non_empty"].contains(conditionOp)
    }

    private func operatorMenu(label: String) -> some View {
        menuRow(label: label, key: "op") {
            if kind == .loop {
                Button("Без условия") { config["op"] = nil }
            }
            ForEach(Self.conditionOperators, id: \.raw) { entry in
                Button(entry.label) { config["op"] = .string(entry.raw) }
            }
        } current: {
            Text(conditionOp.isEmpty ? "Без условия" : (Self.conditionOperators.first(where: { $0.raw == conditionOp })?.label ?? conditionOp))
        }
    }

    private var mergeMode: String {
        if case .string(let value) = config["mode"] { return value }
        return "all"
    }

    private var mergeModeMenu: some View {
        menuRow(label: "Режим слияния", key: "mode") {
            Button("Все указанные результаты") { config["mode"] = .string("all") }
            Button("Доступные результаты") { config["mode"] = .string("any") }
        } current: {
            Text(mergeMode == "any" ? "Доступные результаты" : "Все указанные результаты")
        }
    }

    private func boolMenu(key: String, label: String, onText: String, offText: String) -> some View {
        let current: Bool = {
            if case .bool(let value) = config[key] { return WorkflowConfigInput.includeTaskAttachments(value) }
            return WorkflowConfigInput.includeTaskAttachments(nil)
        }()
        return menuRow(label: label, key: key) {
            Button(onText) { config[key] = .bool(true) }
            Button(offText) { config[key] = .bool(false) }
        } current: {
            Text(current ? onText : offText)
        }
    }

    /// Один контрол для промпта/инструкции: выбор из библиотеки + текстовое поле.
    /// Без дубля «два поля на один ключ» — библиотека заполняет то же значение.
    private func promptTextField(key: String, label: String) -> some View {
        let entry = WorkflowFieldHelp.entry(key, kind: kind)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(spacing: TFSpacing.xs) {
                Text(label)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                Spacer(minLength: 0)
                Menu {
                    if let snippets = promptSnippets, !snippets.isEmpty {
                        ForEach(snippets) { snippet in
                            Button(snippet.title) {
                                config[key] = .string(snippet.body)
                            }
                        }
                    } else if loadingPromptSnippets {
                        Text("Загрузка…")
                    } else if promptSnippetsFailed {
                        Button("Повторить") { Task { await loadPromptSnippets() } }
                    } else {
                        Text("Заготовок пока нет.")
                    }
                    Divider()
                    Button("Очистить") { config[key] = nil }
                } label: {
                    Text("Из библиотеки")
                        .tfText(.caption)
                        .foregroundStyle(Color.tfText)
                }
                .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key).library")
            }
            TextField(entry?.placeholder ?? label,
                      text: binding(key: key, isNumber: false, isList: false), axis: .vertical)
                .lineLimit(2...6)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .padding(TFSpacing.sm)
                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .accessibilityLabel(label)
                .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
        }
    }

    private func field(key: String, label: String,
                       isNumber: Bool = false, isList: Bool = false) -> some View {
        let entry = WorkflowFieldHelp.entry(key, kind: kind)
        return fieldRow(label: label, key: key) {
            TextField(entry?.placeholder ?? label,
                      text: binding(key: key, isNumber: isNumber, isList: isList), axis: .vertical)
                .lineLimit(1...4)
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .padding(TFSpacing.sm)
                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .accessibilityLabel(label)
                .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(key)")
        }
    }

    /// Выбор запуска как в согласованном образце: подпись с «?», поле с точкой
    /// доступности и пометкой источника, а список раскрывается прямо в карточке,
    /// а не системным меню. Смена запуска очищает только поля других запусков.
    private var triggerPicker: some View {
        let choice = triggerChoice
        let help = WorkflowFieldHelp.entry("event", kind: kind)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            triggerLabel("Запуск", helpKey: "event")
            fieldButton {
                HStack(spacing: TFSpacing.xs) {
                    Circle()
                        .fill(choice.available ? Color.tfGreen : Color.tfRed)
                        .frame(width: 8, height: 8)
                    Text(choice.label)
                        .tfText(.meta)
                        .foregroundStyle(Color.tfText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    triggerSourceBadge(choice.source)
                    triggerChevrons
                }
            } action: {
                toggleTriggerMenu("event")
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).event")
            if openTriggerMenu == "event" {
                triggerChoiceList
            }
            if openFieldHelp == "event", let help {
                WorkflowFieldHelpContent(entry: help)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Список всех запусков: точка доступности, название и источник. Красная
    /// точка — только когда источник действительно недоступен; сейчас всё
    /// отвечает, поэтому все точки зелёные.
    private var triggerChoiceList: some View {
        let choices = WorkflowConfigInput.triggerChoices
        return VStack(spacing: 0) {
            ForEach(Array(choices.enumerated()), id: \.element.raw) { index, option in
                Button {
                    config = WorkflowConfigInput.settingTrigger(option.raw, in: config)
                    withAnimation(TFMotion.standard) { openTriggerMenu = nil }
                } label: {
                    HStack(spacing: TFSpacing.sm) {
                        Circle()
                            .fill(option.available ? Color.tfGreen : Color.tfRed)
                            .frame(width: 8, height: 8)
                        Text(option.label)
                            .tfText(.meta)
                            .foregroundStyle(Color.tfText)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: TFSpacing.sm)
                        triggerSourceBadge(option.source)
                    }
                    .padding(.horizontal, TFSpacing.sm)
                    .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                    .contentShape(Rectangle())
                    .background(option.raw == triggerChoice.raw ? Color.tfCard2.opacity(0.6) : Color.clear)
                }
                .buttonStyle(.plain)
                if index < choices.count - 1 { Divider() }
            }
        }
        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
        .transition(.opacity)
    }

    /// Доп. поле появляется только у выбранного запуска и предлагает только
    /// реальные варианты (общие + загруженные с сервера), без ручного ввода.
    private func triggerExtraField(_ spec: WorkflowConfigInput.TriggerField) -> some View {
        let rawOptions = spec.fixedOptions + (triggerResources[spec.resource ?? ""] ?? [])
        let options = rawOptions.reduce(into: [String]()) { acc, item in
            if !acc.contains(item) { acc.append(item) }
        }
        let current = scalar(spec.key)
        return VStack(alignment: .leading, spacing: TFSpacing.xs) {
            triggerLabel(spec.label, helpKey: spec.key)
            fieldButton {
                HStack(spacing: TFSpacing.xs) {
                    Text(current ?? "Не выбрано")
                        .tfText(.meta)
                        .foregroundStyle(current == nil ? Color.tfDim : Color.tfText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    triggerChevrons
                }
            } action: {
                toggleTriggerMenu(spec.key)
            }
            .accessibilityIdentifier("factory.editor.config.\(nodeKey).\(spec.key)")
            if openTriggerMenu == spec.key {
                if options.isEmpty {
                    Text(loadingTriggerResources ? "Загрузка…" : "Нет подключённых вариантов")
                        .tfText(.meta)
                        .foregroundStyle(Color.tfDim)
                        .padding(TFSpacing.sm)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                } else {
                    VStack(spacing: 0) {
                        ForEach(options, id: \.self) { option in
                            Button {
                                config[spec.key] = .string(option)
                                withAnimation(TFMotion.standard) { openTriggerMenu = nil }
                            } label: {
                                HStack(spacing: TFSpacing.sm) {
                                    Text(option)
                                        .tfText(.meta)
                                        .foregroundStyle(Color.tfText)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: TFSpacing.sm)
                                    if option == current {
                                        Image(systemName: "checkmark")
                                            .tfTypeFont(size: 11, weight: .semibold)
                                            .foregroundStyle(Color.tfDim)
                                    }
                                }
                                .padding(.horizontal, TFSpacing.sm)
                                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                                .contentShape(Rectangle())
                                .background(option == current ? Color.tfCard2.opacity(0.6) : Color.clear)
                            }
                            .buttonStyle(.plain)
                            if option != options.last { Divider() }
                        }
                        Divider()
                        Button {
                            config[spec.key] = nil
                            withAnimation(TFMotion.standard) { openTriggerMenu = nil }
                        } label: {
                            Text("Не выбрано")
                                .tfText(.meta)
                                .foregroundStyle(Color.tfDim)
                                .padding(.horizontal, TFSpacing.sm)
                                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                }
            }
            if openFieldHelp == spec.key, let help = WorkflowFieldHelp.entry(spec.key, kind: kind) {
                WorkflowFieldHelpContent(entry: help)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Заголовок поля с «?»: подпись и кнопка пояснения в одной строке.
    private func triggerLabel(_ label: String, helpKey: String) -> some View {
        HStack(spacing: TFSpacing.xs) {
            Text(label)
                .tfText(.meta)
                .foregroundStyle(Color.tfSub)
            if let entry = WorkflowFieldHelp.entry(helpKey, kind: kind) {
                WorkflowFieldHelpButton(entry: entry,
                                        presented: fieldHelpBinding(helpKey))
            }
            Spacer(minLength: 0)
        }
    }

    private func fieldHelpBinding(_ key: String) -> Binding<Bool> {
        Binding(
            get: { openFieldHelp == key },
            set: { open in
                withAnimation(TFMotion.standard) {
                    if open { openFieldHelp = key }
                    else if openFieldHelp == key { openFieldHelp = nil }
                }
            }
        )
    }

    private func toggleTriggerMenu(_ key: String) {
        withAnimation(TFMotion.standard) {
            openTriggerMenu = openTriggerMenu == key ? nil : key
        }
    }

    /// Поле-кнопка того же вида, что остальные поля настройки: тёмная
    /// подложка, высота нажатия и шевроны.
    private func fieldButton<Content: View>(@ViewBuilder content: () -> Content,
                                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            content()
                .padding(TFSpacing.sm)
                .frame(maxWidth: .infinity, minHeight: TFHitTarget.min, alignment: .leading)
                .background(Color.tfFieldDark, in: RoundedRectangle(cornerRadius: TFRadius.md, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func triggerSourceBadge(_ source: String) -> some View {
        Text(source)
            .tfText(.caption)
            .foregroundStyle(Color.tfDim)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.tfCard2, in: Capsule())
    }

    private var triggerChevrons: some View {
        Image(systemName: "chevron.up.chevron.down")
            .tfTypeFont(size: 10, weight: .semibold)
            .foregroundStyle(Color.tfDim)
    }

    /// Поле «выбрать из вариантов»: человек подбирает значение из предложенного
    /// списка, в конфиг пишется сырой raw сервера. Никакого ручного ввода букв.
    private func fieldPicker(
        key: String, label: String,
        options: [(raw: String, label: String)],
        allowsClear: Bool = true
    ) -> some View {
        return menuRow(label: label, key: key) {
            ForEach(options, id: \.raw) { entry in
                Button(entry.label) { config[key] = .string(entry.raw) }
            }
            if allowsClear {
                Divider()
                Button("Очистить") { config[key] = nil }
            }
        } current: {
            Text(WorkflowConfigInput.selectedConfigLabel(key: key, options: options, config: config))
        }
    }

    private func binding(key: String, isNumber: Bool, isList: Bool) -> Binding<String> {
        Binding(
            get: {
                if kind == .skill, key == "instruction", config[key] == nil,
                   case .string(let legacy) = config["prompt"] { return legacy }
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
                if kind == .skill, key == "instruction" { config["prompt"] = nil }
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    config[key] = nil
                } else if isList {
                    config[key] = .array(value.split(whereSeparator: { $0.isWhitespace }).map { .string(String($0)) })
                } else if isNumber, let number = Double(value) {
                    config[key] = .number(number)
                } else if ["instruction", "prompt", "text"].contains(key),
                          let text = WorkflowConfigInput.text(raw) {
                    config[key] = .string(text)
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

/// Экран выбранного шага: назначение, настройки и итог без служебного вывода.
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
    let conditionLinks: [FactoryConditionPresentation.Link]
    let onSave: (_ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?
    let onRemove: () async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var kind: FactoryNodeKind
    @State private var config: [String: JSONValue]
    @State private var saving = false
    @State private var error: String?
    @State private var confirmRemove = false
    @State private var showTechnicalDetails = false

    init(nodeKey: String, title: String, kind: FactoryNodeKind, config: [String: JSONValue],
         status: String?, statusLabel: String?, statusError: String?, output: JSONValue?,
         artifacts: [ApiFactoryArtifact], editable: Bool,
         conditionLinks: [FactoryConditionPresentation.Link] = [],
         onSave: @escaping (_ title: String, _ kind: FactoryNodeKind, _ config: [String: JSONValue]) async -> String?,
         onRemove: @escaping () async -> String?) {
        self.nodeKey = nodeKey
        self.status = status
        self.statusLabel = statusLabel
        self.statusError = statusError
        self.output = output
        self.artifacts = artifacts
        self.editable = editable
        self.conditionLinks = conditionLinks
        self.onSave = onSave
        self.onRemove = onRemove
        _title = State(initialValue: title)
        _kind = State(initialValue: kind)
        _config = State(initialValue: config)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    overviewSection
                    if editable { editSections }
                    if kind == .condition { conditionBranches }
                    // «Выполнение» показывается только когда есть что показать:
                    // пустая секция расходилась с согласованной структурой
                    // «Что делает» + «Настройки».
                    if status != nil || statusError != nil || output != nil {
                        resultSection
                    }
                    technicalSection
                    if let error {
                        Section { TFErrorBanner(error, variant: .block) }
                    }
                    if editable && kind != .trigger { removeSection }
                }
                .onPreferenceChange(WorkflowHelpRevealPreferenceKey.self) { anchor in
                    guard let anchor else { return }
                    withAnimation(TFMotion.standard) { proxy.scrollTo(anchor, anchor: .center) }
                }
            }
            .navigationTitle(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? kind.title : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("К графу")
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
        .tint(Color.tfText)
        .presentationBackground(Color.tfSheetBackground)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .confirmationDialog("Удалить узел?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { Task { await remove() } }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Узел исчезнет из графа шаблона вместе со связями.")
        }
    }

    // MARK: Секции

    private var overviewSection: some View {
        Section("Что делает") {
            Text(kind == .condition
                 ? FactoryConditionPresentation.question(config)
                 : FactoryNodeCardText.purpose(kind: kind, config: config))
                .tfText(.body)
                .foregroundStyle(Color.tfText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var editSections: some View {
        Section(kind == .condition ? "Что проверяем" : "Настройки") {
            FactoryConfigFields(config: $config, nodeKey: nodeKey, kind: kind, showsKindHeading: false)
            // Название/тип узла скрыты: тип задаётся при создании, переименование — не здесь.
        }
    }

    private var conditionBranches: some View {
        let groups = Dictionary(grouping: conditionLinks) {
            FactoryConditionPresentation.branch(when: $0.when, artifactKey: $0.artifactKey, config: config)
        }
        let conditional: [FactoryConditionPresentation.Branch] = [.yes, .no]
        let general: [FactoryConditionPresentation.Branch] = [.either, .other]
        return Section {
            ForEach(conditional + general.filter { groups[$0] != nil }, id: \.self) { branch in
                let targets = (groups[branch] ?? []).map(\.title)
                LabeledContent(branch.rawValue, value: targets.isEmpty ? "Не подключено" : targets.joined(separator: ", "))
            }
        } header: {
            Text("Куда пойдёт граф")
        } footer: {
            Text("Связи меняются на полотне графа.")
        }
        .accessibilityIdentifier("factory.node.condition-branches")
    }

    @ViewBuilder
    private var resultSection: some View {
        Section("Выполнение") {
            if let statusLabel {
                Label(statusLabel, systemImage: "circle.fill")
                    .tfText(.meta)
                    .foregroundStyle(runStatusTint)
            } else {
                Text("Для этого шага ещё нет данных запуска.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
            if let statusError, !statusError.isEmpty {
                TFErrorBanner(statusError, variant: .block)
            }
            if let output, let result = FactoryNodeCardText.result(kind: kind, output: output) {
                Text(result).tfText(.body).foregroundStyle(Color.tfText)
            } else if output != nil {
                Text("Данные шага доступны в технических подробностях.")
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
            }
        }
    }

    @ViewBuilder
    private var technicalSection: some View {
        if output != nil || !artifacts.isEmpty || (!editable && !config.isEmpty) {
            Section {
                DisclosureGroup("Технические подробности", isExpanded: $showTechnicalDetails) {
                    if showTechnicalDetails {
                        if let output {
                            Text("Результат запуска").tfText(.body).fontWeight(.semibold)
                            ForEach(FactoryOutput.rows(output)) { row in
                                FactoryOutputRowView(row: row)
                            }
                        }
                        if !artifacts.isEmpty {
                            Text("Артефакты").tfText(.body).fontWeight(.semibold)
                            ForEach(artifacts) { artifact in
                                LabeledContent(artifact.artifactKey, value: artifact.summary)
                            }
                        }
                        if !editable, !config.isEmpty {
                            Text("Настройки узла").tfText(.body).fontWeight(.semibold)
                            ForEach(FactoryOutput.rows(.object(config))) { row in
                                FactoryOutputRowView(row: row)
                            }
                        }
                    }
                }
                .accessibilityIdentifier("factory.node.technical-details")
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
        let settings = kind == .skill ? WorkflowConfigInput.skillSettingsForSave(config) : config
        if let failure = await onSave(title, kind, settings) { error = failure } else { dismiss() }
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
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: TFSpacing.sm) {
                        if let selectedKind = kind {
                            Text(placeText).tfText(.meta).foregroundStyle(Color.tfSub)
                            WorkflowLabeledField(label: "Название узла", entry: nil) {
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
                .onPreferenceChange(WorkflowHelpRevealPreferenceKey.self) { anchor in
                    guard let anchor else { return }
                    withAnimation(TFMotion.standard) { proxy.scrollTo(anchor, anchor: .center) }
                }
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
        let settings = kind == .skill ? WorkflowConfigInput.skillSettingsForSave(config) : config
        if let failure = await onSave(key, trimmedTitle, kind, settings) { error = failure } else { dismiss() }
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

/// Условие срабатывания связи. Список известных значений один на все
/// поверхности; незнакомое значение с сервера показывается как есть и не
/// теряется при правке соседних полей.
struct WorkflowEdgeWhenOption: Identifiable {
    let raw: String
    let label: String
    var id: String { raw }
}

enum WorkflowEdgeWhen {
    static let defaultRaw = "on_success"

    static let options: [WorkflowEdgeWhenOption] = [
        WorkflowEdgeWhenOption(raw: "on_success", label: "После успеха"),
        WorkflowEdgeWhenOption(raw: "on_failure", label: "После ошибки"),
        WorkflowEdgeWhenOption(raw: "always", label: "Всегда"),
    ]

    static func label(_ raw: String) -> String {
        options.first(where: { $0.raw == raw })?.label ?? raw
    }
}

/// Операции шаблона над связями — те же строки, что принимает сервер
/// (`POST /factories/:slug/ops`), из одного места для всех поверхностей.
enum FactoryEdgeOps {
    static func add(from: String, to: String, when: String = WorkflowEdgeWhen.defaultRaw) -> JSONValue {
        .object([
            "op": .string("add_edge"),
            "edge": .object([
                "from": .string(from),
                "to": .string(to),
                "when": .string(when),
            ]),
        ])
    }

    static func remove(from: String, to: String) -> JSONValue {
        .object(["op": .string("remove_edge"), "from": .string(from), "to": .string(to)])
    }
}

/// Импорт JSON-схемы шаблона.
struct FactoryImportSheet: View {
    let onImport: (_ text: String) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    /// Импорт уже отправлен: кнопка гаснет, двойной тап не создаёт
    /// два шаблона.
    @State private var importing = false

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
                    Button(importing ? "Импортирую" : "Импортировать") { Task { await submit() } }
                        .disabled(importing || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("factory.import.submit")
                }
            }
        }
        .tint(Color.tfText)
        .presentationBackground(Color.tfSheetBackground)
    }

    private func submit() async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !importing else { return }
        importing = true
        defer { importing = false }
        if let failure = await onImport(trimmed) { error = failure } else { dismiss() }
    }
}
