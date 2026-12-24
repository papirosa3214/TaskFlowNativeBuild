import XCTest
@testable import TaskFlow

/// Строки «Состояния системы» — только поломки самого TaskFlow
/// (`GET /api/system-state`, владелец 19.11.2026). Проверки инфра-сервиса
/// `.110:5198` в сводку больше не входят.
///
/// Карточка 6dee5bc3: поломка, чью карточку починки отправили в архив,
/// исчезает из сводки. Держит это сервер: архивные поломки в `incidents`
/// не попадают, `closed` остаётся в ответе (разбор проверяем ниже).
final class SystemSummaryClosedIncidentTests: XCTestCase {

    // Живой ответ `GET /api/system-state`: одна живая поломка и одна
    // закрытая — с тем же ключом (ключ поломки один на причину).
    private let stateJSON = """
    {"from":"2026-10-21T00:00:00.000Z",
     "counts":{"total":1,"open":1,"fixed":0,"in_work":0},
     "incidents":[{"id":"live-1","key":"automerge-dirty","title":"Автослияние стоит","fixed":false,
                   "state":null,"assignee_name":null,"work_seconds":0,"workers":[]}],
     "closed":[{"id":"closed-1","key":"automerge-dirty"}],
     "workers":[]}
    """

    // Старый сервер: поля `closed` ещё нет — это не поломка.
    private let oldStateJSON = """
    {"from":"2026-10-21T00:00:00.000Z",
     "counts":{"total":0,"open":0,"fixed":0,"in_work":0},
     "incidents":[],"workers":[]}
    """

    private func decode(_ json: String) throws -> SystemState {
        try JSONDecoder().decode(SystemState.self, from: Data(json.utf8))
    }

    private func liveIncident() -> SystemState.Incident {
        SystemState.Incident(id: "live-1", key: "automerge-dirty", title: "Автослияние стоит",
                             fixed: false, state: nil, assignee_name: nil,
                             work_seconds: 0, workers: [], kind: nil, task_id: nil, can_create_task: nil, description: nil, priority: nil)
    }

    // MARK: - Разбор ответа сервера

    func test_closedIncidentsAreDecoded() throws {
        let state = try decode(stateJSON)
        XCTAssertEqual(state.closed.count, 1)
        XCTAssertEqual(state.closed.first?.id, "closed-1")
        XCTAssertEqual(state.closed.first?.key, "automerge-dirty")
    }

    func test_serverWithoutClosedFieldIsNotAnError() throws {
        let state = try decode(oldStateJSON)
        XCTAssertTrue(state.closed.isEmpty)
    }

    // MARK: - Строки сводки

    /// Владелец 19.11.2026: «Состояние системы» — только поломки самого
    /// TaskFlow. Строки идут из `incidents` ответа `GET /api/system-state`
    /// один к одному, без списка проверок инфра-сервиса.
    func test_rowsComeOnlyFromIncidents() throws {
        let state = try decode(stateJSON)
        let rows = SystemSummaryItem.compose(incidents: state.incidents)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.id, "live-1")
        XCTAssertEqual(rows.first?.title, "Автослияние стоит")
        XCTAssertEqual(rows.first?.kind, .broken)
    }

    /// Поломка, чью карточку починки отправили в архив, из сводки исчезает:
    /// сервер исключает её из `incidents`, а список `closed` строк не даёт.
    func test_closedIncidentDoesNotProduceARow() throws {
        let state = try decode(stateJSON)
        XCTAssertEqual(state.closed.first?.id, "closed-1")
        let rows = SystemSummaryItem.compose(incidents: state.incidents)
        XCTAssertFalse(rows.contains { $0.id == "closed-1" })
    }

    /// Починенная поломка остаётся в сводке отдельной строкой «Починено».
    func test_fixedIncidentIsAReplacedRow() {
        let fixed = SystemState.Incident(id: "live-2", key: "automerge-dirty",
                                         title: "Автослияние стоит", fixed: true, state: nil,
                                         assignee_name: nil, work_seconds: 0, workers: [], kind: nil, task_id: nil, can_create_task: nil, description: nil, priority: nil)
        let rows = SystemSummaryItem.compose(incidents: [liveIncident(), fixed])
        XCTAssertEqual(rows.map(\.kind), [.broken, .repaired])
        XCTAssertEqual(rows.map(\.id), ["live-1", "live-2"])
    }

    /// Пустое состояние — пустая сводка: строк проверок больше неоткуда взять.
    func test_emptyStateGivesNoRows() throws {
        let state = try decode(oldStateJSON)
        XCTAssertTrue(SystemSummaryItem.compose(incidents: state.incidents).isEmpty)
    }

    // MARK: - Реакция на архив

    /// Карточка ушла в архив — экран «Состояние системы» должен узнать и
    /// перечитать сводку. Событие приходит по WS как `task:archived`.
    @MainActor
    func test_archivedTaskBumpsRevision() throws {
        let store = TaskStore(apiClient: APIClient())
        let archived = #"{"id":"archive-test","title":"Поломка","status":"active","archived_at":"2026-10-21 01:00:00","labels":[],"subtasks":[]}"#
        let event = try XCTUnwrap(RealtimeEvent.parse(Data("{\"type\":\"task:archived\",\"task\":\(archived)}".utf8)))
        XCTAssertEqual(store.archivedRevision, 0)
        store.apply(event)
        XCTAssertEqual(store.archivedRevision, 1)
    }
}
