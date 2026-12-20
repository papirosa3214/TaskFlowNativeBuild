import Foundation

/// Логика полотна плана: уровни этапов, видимые связи, раскладка и то,
/// какую правку плана собирает каждый плюс. Без интерфейса, чтобы проверяться
/// без симулятора (`Tests/CoordinationBoardTests.swift`).
enum CoordinationBoard {
    struct Metrics: Equatable {
        var cardWidth: CGFloat
        var cardHeight: CGFloat
        var columnGap: CGFloat
        var levelGap: CGFloat
        var plusSize: CGFloat
    }

    struct Link: Hashable {
        let from: String
        let to: String
    }

    /// Заготовка нового этапа: куда его поставил плюс. Владелец может её
    /// поменять в редакторе до сохранения.
    struct StepPreset: Hashable {
        var roleKey: String? = nil
        var after: [String] = []
        var before: [String] = []
    }

    struct Layout: Equatable {
        var size: CGSize = .zero
        var centers: [String: CGPoint] = [:]
        /// По одному плюсу на уровень, в том же порядке, что уровни.
        var besidePlus: [CGPoint] = []
        var endPlus: CGPoint? = nil
        /// Точка входного узла «Триггер» над первым уровнем, если он показан.
        var triggerCenter: CGPoint? = nil
        /// Корневые этапы, к которым тянется связь от триггера.
        var rootSlots: [String] = []
    }

    /// Потолок сервера, `MAX_PLAN_NODES` в `planMutations.ts`.
    static let maxStages = 16
    /// Размер входного узла «Триггер» на полотне.
    static let triggerSize = CGSize(width: 150, height: 44)
    /// Зазор между триггером и первым уровнем этапов.
    static let triggerGap: CGFloat = 32

    private static let orchestratorRoles: Set<String> = ["code_orchestrator", "orchestrator"]

    /// План из одного оркестратора: команды в нём нет, роли зовёт сам
    /// оркестратор. Профиль решает и после того, как он позвал роли.
    static func isOrchestratorOnly(_ plan: ApiCollaborationPlan) -> Bool {
        if plan.profile == "orchestrated" { return true }
        return !plan.nodes.isEmpty && plan.nodes.allSatisfy { orchestratorRoles.contains($0.roleKey) }
    }

    /// Этапы по уровням сверху вниз: этап стоит ниже самой длинной цепочки,
    /// которую ждёт; этапы одного уровня идут параллельно.
    static func levels(slots: [String], edges: [Link]) -> [[String]] {
        let known = Set(slots)
        var level = Dictionary(uniqueKeysWithValues: slots.map { ($0, 0) })
        // Проходов не больше числа этапов: сломанный цикл не зациклит экран.
        for _ in slots.indices {
            var changed = false
            for edge in edges where known.contains(edge.from) && known.contains(edge.to) {
                let next = (level[edge.from] ?? 0) + 1
                if (next < slots.count) && (next > (level[edge.to] ?? 0)) {
                    level[edge.to] = next
                    changed = true
                }
            }
            if !changed { break }
        }
        let grouped = Dictionary(grouping: slots) { level[$0] ?? 0 }
        return grouped.keys.sorted().compactMap { grouped[$0] }
    }

    static func levels(of plan: ApiCollaborationPlan) -> [[String]] {
        levels(slots: plan.nodes.map(\.slotKey),
               edges: plan.edges.map { Link(from: $0.fromSlotKey, to: $0.toSlotKey) })
    }

    /// Связи для рисования. Связь, которую уже выражает цепочка через другие
    /// этапы, не рисуется: вставка этапа оставляет на сервере и прямую связь.
    static func visibleLinks(slots: Set<String>, edges: [Link]) -> [Link] {
        var links: [Link] = []
        for edge in edges where slots.contains(edge.from) && slots.contains(edge.to) {
            if !links.contains(edge) { links.append(edge) }
        }
        return links.filter { !reaches($0.from, $0.to, in: links, skipping: $0) }
    }

    static func visibleLinks(of plan: ApiCollaborationPlan) -> [Link] {
        visibleLinks(slots: Set(plan.nodes.map(\.slotKey)),
                     edges: plan.edges.map { Link(from: $0.fromSlotKey, to: $0.toSlotKey) })
    }

    private static func reaches(_ start: String, _ target: String, in links: [Link], skipping: Link) -> Bool {
        var seen: Set<String> = [start]
        var stack = [start]
        while let current = stack.popLast() {
            for link in links where link.from == current && link != skipping {
                if link.to == target { return true }
                if seen.insert(link.to).inserted { stack.append(link.to) }
            }
        }
        return false
    }

    static func insert(between from: String, and to: String) -> StepPreset {
        StepPreset(after: [from], before: [to])
    }

    /// Ещё один этап на этом уровне: ждёт то же, что уровень, а следующие
    /// этапы ждут и его. Начатый этап ждать новый заставить нельзя.
    static func beside(level: [String], order: [String], edges: [Link], pending: Set<String>) -> StepPreset {
        let own = Set(level)
        let preds = Set(edges.filter { own.contains($0.to) }.map(\.from)).subtracting(own)
        let next = Set(edges.filter { own.contains($0.from) }.map(\.to))
            .subtracting(own).intersection(pending)
        return StepPreset(after: order.filter { preds.contains($0) }, before: order.filter { next.contains($0) })
    }

    static func beside(level: [String], in plan: ApiCollaborationPlan, pending: Set<String>) -> StepPreset {
        beside(level: level, order: plan.nodes.map(\.slotKey),
               edges: plan.edges.map { Link(from: $0.fromSlotKey, to: $0.toSlotKey) }, pending: pending)
    }

    /// Новый этап в конец: ждёт всё, что сейчас замыкает цепочки.
    static func atEnd(slots: [String], edges: [Link]) -> StepPreset {
        let hasNext = Set(edges.filter { slots.contains($0.to) }.map(\.from))
        return StepPreset(after: slots.filter { !hasNext.contains($0) })
    }

    static func atEnd(of plan: ApiCollaborationPlan) -> StepPreset {
        let alive = plan.nodes.filter { !$0.isSkipped }.map(\.slotKey)
        let aliveSet = Set(alive)
        return atEnd(slots: alive, edges: plan.edges
            .filter { aliveSet.contains($0.fromSlotKey) && aliveSet.contains($0.toSlotKey) }
            .map { Link(from: $0.fromSlotKey, to: $0.toSlotKey) })
    }

    /// Распараллелить этап: та же роль на том же месте цепочки.
    static func split(_ node: ApiCollaborationPlanNode, in plan: ApiCollaborationPlan, pending: Set<String>) -> StepPreset {
        var preset = beside(level: [node.slotKey], in: plan, pending: pending)
        preset.roleKey = node.roleKey
        return preset
    }

    /// Дописать задачу: написанное раньше остаётся.
    static func appended(_ text: String, to existing: String?) -> String {
        let addition = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = (existing ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return current.isEmpty ? addition : current + "\n\n" + addition
    }

    static func canGrow(_ plan: ApiCollaborationPlan) -> Bool {
        plan.nodes.count < maxStages
    }

    /// Раскладка считается сама: владелец не двигает карточки, он меняет план.
    /// При `trigger` над первым уровнем резервируется место под входной узел.
    static func layout(levels: [[String]], metrics: Metrics, editable: Bool, minWidth: CGFloat,
                       trigger: Bool = false) -> Layout {
        let side = editable ? metrics.columnGap + metrics.plusSize : 0
        func rowWidth(_ level: [String]) -> CGFloat {
            CGFloat(level.count) * metrics.cardWidth + CGFloat(max(0, level.count - 1)) * metrics.columnGap + side
        }
        let hasTrigger = trigger && !levels.isEmpty
        let width = max(levels.map(rowWidth).max() ?? 0, minWidth, hasTrigger ? triggerSize.width : 0)
        var layout = Layout()
        if hasTrigger {
            layout.triggerCenter = CGPoint(x: width / 2, y: triggerSize.height / 2)
            layout.rootSlots = levels.first ?? []
        }
        var top: CGFloat = hasTrigger ? triggerSize.height + triggerGap : 0
        for level in levels {
            var x = (width - rowWidth(level)) / 2
            for slot in level {
                layout.centers[slot] = CGPoint(x: x + metrics.cardWidth / 2, y: top + metrics.cardHeight / 2)
                x += metrics.cardWidth + metrics.columnGap
            }
            if editable {
                layout.besidePlus.append(CGPoint(x: x + metrics.plusSize / 2, y: top + metrics.cardHeight / 2))
            }
            top += metrics.cardHeight + metrics.levelGap
        }
        let bottom = levels.isEmpty ? 0 : top - metrics.levelGap
        var height = bottom
        if editable {
            let plus = CGPoint(x: width / 2, y: bottom + metrics.levelGap / 2)
            layout.endPlus = plus
            height = plus.y + metrics.plusSize / 2
        }
        layout.size = CGSize(width: width, height: height)
        return layout
    }

    /// Готовый вид «по размеру»: весь план помещается в видимую область
    /// под верхним отступом (шапка, статус-строка) и встаёт по центру.
    struct Fit: Equatable {
        var zoom: CGFloat
        var pan: CGSize
    }

    /// Расчёт «по размеру» для окна и полноэкранного полотна. Один и тот же
    /// расчёт используется при открытии, смене размера окна и по кнопке.
    ///
    /// `trailingInset` — место под хром справа (вертикальный блок кнопок
    /// масштаба и запуска): содержимое не должно уезжать под него. Это
    /// добавка к `horizontalInset` только с правой стороны, поэтому слева
    /// поля остаются симметричными прежним.
    static func fit(size: CGSize, viewport: CGSize, topInset: CGFloat = 0,
                    horizontalInset: CGFloat = 0, bottomInset: CGFloat = 0,
                    trailingInset: CGFloat = 0) -> Fit {
        guard size.width > 0, size.height > 0, viewport.width > 0, viewport.height > 0 else {
            return Fit(zoom: 1, pan: CGSize(width: horizontalInset, height: topInset))
        }
        let leading = horizontalInset
        let trailing = horizontalInset + trailingInset
        let availableWidth = max(1, viewport.width - leading - trailing)
        let availableHeight = max(1, viewport.height - topInset - bottomInset)
        let scale = min(1, min(availableWidth / size.width, availableHeight / size.height))
        // Нижняя граница та же, что у общего диапазона зума: иначе «по размеру»
        // на широком графе упирается в 35% и обрезает края, хотя полотно умеет 30%.
        let zoom = min(1, max(TFGraph.zoom.lowerBound, scale))
        let pan = CGSize(
            width: leading + (availableWidth - size.width * zoom) / 2,
            height: topInset + max(0, (availableHeight - size.height * zoom) / 2)
        )
        return Fit(zoom: zoom, pan: pan)
    }
}

/// Что показывает шапка плана. Оркестратор на экране — одна сессия, хотя в плане
/// у него два шага: разложить работу и собрать итог.
enum MissionProgress {
    struct Slot: Equatable {
        let key: String
        let roleKey: String
        let isDone: Bool
        let isActive: Bool
        let needsOwner: Bool
        let isSkipped: Bool
    }

    private static let orchestratorRoles: Set<String> = ["code_orchestrator", "orchestrator"]
    /// Ключи шагов оркестратора: сервер, `orchestratedPlan.ts`.
    private static let assembleSlot = "assemble"

    static func status(slots: [Slot], paused: Bool) -> String {
        let alive = slots.filter { !$0.isSkipped }
        if paused { return "На паузе" }
        if !alive.isEmpty, alive.allSatisfy(\.isDone) { return "Завершена" }
        if alive.contains(where: \.needsOwner) { return "Ждёт вас" }
        let active = alive.filter(\.isActive)
        if active.isEmpty { return "Ждёт запуска" }
        if active.contains(where: { $0.key == assembleSlot }) { return "Оркестратор собирает итог" }
        if active.allSatisfy({ orchestratorRoles.contains($0.roleKey) }) { return "Оркестратор раскладывает работу" }
        return "Команда работает"
    }

    static func progress(slots: [Slot]) -> (done: Int, total: Int) {
        let alive = slots.filter { !$0.isSkipped }
        return (alive.filter(\.isDone).count, alive.count)
    }

    /// Сессии по порядку: сначала оркестратор на текущем шаге, потом команда.
    static func sessions(slots: [Slot]) -> [String] {
        let own = slots.filter { orchestratorRoles.contains($0.roleKey) }
        let team = slots.filter { !orchestratorRoles.contains($0.roleKey) }.map(\.key)
        guard let current = currentOrchestratorStep(own) else { return team }
        return [current] + team
    }

    private static func currentOrchestratorStep(_ own: [Slot]) -> String? {
        if let assemble = own.first(where: { $0.key == assembleSlot && ($0.isActive || $0.isDone || $0.needsOwner) }) {
            return assemble.key
        }
        return own.first(where: { !$0.isSkipped })?.key
    }

    /// Какую сессию открыть сразу: где работа идёт, иначе где ждут владельца, иначе оркестратора.
    static func defaultSession(slots: [Slot]) -> String? {
        let order = sessions(slots: slots)
        let bySlot = Dictionary(uniqueKeysWithValues: slots.map { ($0.key, $0) })
        return order.first { bySlot[$0]?.isActive == true }
            ?? order.first { bySlot[$0]?.needsOwner == true }
            ?? order.first
    }

    /// Паузить есть что, пока работа не закончена; снять паузу можно всегда.
    static func canPause(slots: [Slot], paused: Bool) -> Bool {
        if paused { return true }
        return slots.contains { !$0.isSkipped && !$0.isDone }
    }

    static func duration(seconds: Int) -> String {
        let total = max(0, seconds)
        return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
    }

    static func tokens(_ count: Int) -> String {
        if count <= 0 { return "—" }
        if count < 1000 { return "\(count)" }
        if count < 1_000_000 { return "\(Int((Double(count) / 1000).rounded())) тыс." }
        let millions = (Double(count) / 1_000_000 * 10).rounded() / 10
        return String(format: "%.1f млн", millions).replacingOccurrences(of: ".", with: ",")
    }
}
