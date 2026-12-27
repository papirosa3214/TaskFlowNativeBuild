import SwiftUI
import Observation

/// Фон полотна для превью и полного экрана: глубокий тёмно-серый тон
/// карточек (Color.tfCardDeep следует настройке тона карточек).
/// Сетка живёт внутри канваса (`WorkflowGridBackground` в DesignSystem/Graph).
struct WorkflowCanvasBackground: View {
    var body: some View {
        Color.tfCardDeep
    }
}

/// Что открыто шторкой поверх полотна. Состояние живёт в `PlanWindowModel`,
/// поэтому перерисовка карточки или смена размера окна не закрывает редактор.
/// У нового узла свой стабильный UUID: id шторки не меняется от пересчёта
/// подсказок о месте в графе.
enum PlanWindowSheet: Identifiable, Equatable {
    case stage(String)
    case add(id: UUID, preset: CoordinationBoard.StepPreset)

    var id: String {
        switch self {
        case .stage(let slot): "stage-\(slot)"
        case .add(let id, _): "add-\(id.uuidString)"
        }
    }
}

/// Данные окна рабочего процесса в карточке: фабричный граф (шаблон или
/// снимок запущенного процесса) с видами узлов. Одна модель на превью
/// и на полноэкранный стол — переход не перезагружает граф и не теряет место.
/// Раньше источником был план совместной работы (`ApiCollaborationPlanNode`);
/// сервер перевёл новые запуски на фабрику (MAK-410), и полотно переехало
/// на те же узлы с видами.
@MainActor @Observable
final class PlanWindowModel {
    let factory = FactoryWorkflowModel()
    var sheet: PlanWindowSheet?
    private(set) var loaded = false
    private(set) var taskID: String?
    @ObservationIgnored private var loadedTrigger: String?
    @ObservationIgnored private var inFlightLoad: (trigger: String?, task: Task<Void, Never>)?

    var displayError: String? { factory.error }
    var runActive: Bool { factory.runActive }

    /// Загрузка — отдельной задачей: смена триггера (realtime revision)
    /// отменяет ожидание в `.task`, но не саму загрузку, иначе шаблон
    /// не успевает подгрузиться до отмены.
    func load(taskID: String, trigger: String? = nil) async {
        if let trigger, loadedTrigger == trigger, loaded { return }
        if let inFlight = inFlightLoad {
            await inFlight.task.value
            if inFlight.trigger == trigger, loaded { return }
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.taskID = taskID
            await self.factory.load(taskID: taskID)
            self.loaded = true
            self.loadedTrigger = trigger
        }
        inFlightLoad = (trigger, task)
        await task.value
        if inFlightLoad?.trigger == trigger { inFlightLoad = nil }
    }

    func openGraph(slug: String, version: Int? = nil) async {
        await factory.openGraph(slug: slug, version: version)
        loaded = true
    }

    /// Последняя попытка по каждому узлу снимка запуска.
    private var latestNodeRuns: [String: ApiFactoryNodeRun] {
        var result: [String: ApiFactoryNodeRun] = [:]
        for run in factory.detail?.nodeRuns ?? [] where run.attempt >= (result[run.nodeKey]?.attempt ?? -1) {
            result[run.nodeKey] = run
        }
        return result
    }

    /// Узлы активного запуска — снимок; иначе шаблон (новый запуск покажет
    /// его же снимок); иначе последний завершённый запуск.
    var canvasNodes: [WorkflowCanvasNode] {
        let runs = latestNodeRuns
        if factory.runActive, let detail = factory.detail {
            return detail.nodes.map {
                WorkflowCanvasNode(key: $0.nodeKey, title: $0.title, kind: $0.kind,
                                   status: runs[$0.nodeKey]?.status ?? "queued")
            }
        }
        if let template = factory.template {
            let sameRun = factory.detail?.run.templateSlug == template.slug
            return template.nodes.map {
                WorkflowCanvasNode(key: $0.key, title: $0.title, kind: $0.kind,
                                   status: sameRun ? (runs[$0.key]?.status ?? "pending") : "pending")
            }
        }
        if let detail = factory.detail {
            return detail.nodes.map {
                WorkflowCanvasNode(key: $0.nodeKey, title: $0.title, kind: $0.kind,
                                   status: runs[$0.nodeKey]?.status ?? "pending")
            }
        }
        return []
    }

    /// Рёбра активного графа с условием перехода и артефактом — для
    /// конструктора полотна (образец WorkflowBlueprint).
    var canvasEdgeDefs: [(from: String, to: String, when: String, artifactKey: String?)] {
        if factory.runActive, let detail = factory.detail {
            return detail.edges.map { ($0.fromNodeKey, $0.toNodeKey, $0.when, $0.artifactKey) }
        }
        if let template = factory.template {
            return (template.edges ?? []).map { ($0.from, $0.to, $0.when, $0.artifactKey) }
        }
        if let detail = factory.detail {
            return detail.edges.map { ($0.fromNodeKey, $0.toNodeKey, $0.when, $0.artifactKey) }
        }
        return []
    }

    var canvasEdges: [CoordinationBoard.Link] {
        canvasEdgeDefs.map { CoordinationBoard.Link(from: $0.from, to: $0.to) }
    }

    /// Определение узла для шторки: название, вид, конфиг.
    func nodeDef(for key: String) -> (title: String, kind: FactoryNodeKind, config: [String: JSONValue])? {
        if let template = factory.template, let node = template.nodes.first(where: { $0.key == key }) {
            return (node.title, node.kind, Self.configDict(node.config))
        }
        if let detail = factory.detail, let node = detail.nodes.first(where: { $0.nodeKey == key }) {
            return (node.title, node.kind, Self.configDict(node.config))
        }
        return nil
    }

    /// Статус попытки, ошибка, выход и артефакты узла из снимка запуска.
    /// Сырой статус отдаётся рядом с подписью: цвет берётся из общей палитры
    /// `WorkflowStatusStyle`, а не пересчитывается по русской подписи.
    func runInfo(for key: String) -> (status: String?, label: String?, error: String?, output: JSONValue?, artifacts: [ApiFactoryArtifact]) {
        guard let run = latestNodeRuns[key] else { return (nil, nil, nil, nil, []) }
        let node = WorkflowCanvasNode(key: key, title: "", kind: nil, status: run.status)
        let artifacts = (factory.detail?.artifacts ?? []).filter { $0.nodeKey == key }
        return (run.status, node.stateLabel, run.error, run.output, artifacts)
    }

    private static func configDict(_ value: JSONValue) -> [String: JSONValue] {
        if case .object(let dict) = value { return dict }
        return [:]
    }

    /// Добавить узел в конец графа или после выбранного узла (с разрывом
    /// одиночной исходящей связи, как в конструкторе полотна).
    /// Сохраняется новой версией шаблона.
    func addNode(key: String, title: String, kind: FactoryNodeKind,
                 config: [String: JSONValue], after: String?) async -> String? {
        var ops: [JSONValue] = [.object([
            "op": .string("add_node"),
            "node": .object([
                "key": .string(key),
                "kind": .string(kind.rawValue),
                "title": .string(title),
                "config": .object(config),
                "output_contract": .object([:]),
            ]),
        ])]
        if let after, kind != .trigger,
           factory.template?.nodes.contains(where: { $0.key == after }) == true {
            ops.append(.object([
                "op": .string("add_edge"),
                "edge": .object([
                    "from": .string(after),
                    "to": .string(key),
                    "when": .string("on_success"),
                ]),
            ]))
            let outgoing = (factory.template?.edges ?? []).filter { $0.from == after }
            if outgoing.count == 1, let successor = outgoing.first, successor.to != key {
                ops.append(.object([
                    "op": .string("add_edge"),
                    "edge": .object([
                        "from": .string(key),
                        "to": .string(successor.to),
                        "when": .string("on_success"),
                    ]),
                ]))
                ops.append(.object([
                    "op": .string("remove_edge"),
                    "from": .string(after),
                    "to": .string(successor.to),
                ]))
            }
        }
        return await factory.applyOps(ops, taskID: taskID)
    }

    /// Добавить узел по плюсу полотна: узел с видом и конфигом плюс рёбра
    /// из заготовки места. Сохраняется новой версией шаблона.
    func addNode(preset: CoordinationBoard.StepPreset, key: String, title: String,
                 kind: FactoryNodeKind, config: [String: JSONValue]) async -> String? {
        var ops: [JSONValue] = [.object([
            "op": .string("add_node"),
            "node": .object([
                "key": .string(key),
                "kind": .string(kind.rawValue),
                "title": .string(title),
                "config": .object(config),
                "output_contract": .object([:]),
            ]),
        ])]
        for from in preset.after {
            ops.append(.object(["op": .string("add_edge"),
                                "edge": .object(["from": .string(from), "to": .string(key), "when": .string("on_success")])]))
        }
        for to in preset.before {
            ops.append(.object(["op": .string("add_edge"),
                                "edge": .object(["from": .string(key), "to": .string(to), "when": .string("on_success")])]))
        }
        return await factory.applyOps(ops, taskID: taskID)
    }

    func updateNode(key: String, title: String, kind: FactoryNodeKind, config: [String: JSONValue]) async -> String? {
        let ops: [JSONValue] = [.object([
            "op": .string("update_node"),
            "key": .string(key),
            "patch": .object([
                "kind": .string(kind.rawValue),
                "title": .string(title),
                "config": .object(config),
            ]),
        ])]
        return await factory.applyOps(ops, taskID: taskID)
    }

    func removeNode(key: String) async -> String? {
        if factory.template?.nodes.first(where: { $0.key == key })?.kind == .trigger {
            return "Триггер удалить нельзя: это точка входа графа."
        }
        let ops: [JSONValue] = [.object(["op": .string("remove_node"), "key": .string(key)])]
        return await factory.applyOps(ops, taskID: taskID)
    }
}

func factoryRunStatusTitle(_ status: String) -> String {
    // Один источник подписей: те же слова, что у узлов и полотна.
    WorkflowStatusStyle(status).label
}
