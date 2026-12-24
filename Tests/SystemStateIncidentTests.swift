import Foundation
import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif

final class SystemStateIncidentTests: XCTestCase {
    private func incident(_ additional: String) throws -> SystemState.Incident {
        let json = "{\"id\":\"alert-1\",\"key\":\"test\",\"title\":\"Сбой\",\"fixed\":false,\"work_seconds\":0,\"workers\":[]\(additional)}"
        return try JSONDecoder().decode(SystemState.Incident.self, from: Data(json.utf8))
    }

    func testNeverPassAnAlertIdAsTaskId() throws {
        let alert = try incident(#","kind":"alert","can_create_task":true,"description":"Подробности","priority":2"#)
        XCTAssertNil(alert.repairTaskID)
        XCTAssertEqual(alert.can_create_task, true) // legacy payload is still decoded
        XCTAssertEqual(alert.description, "Подробности")
        XCTAssertEqual(alert.priority, 2)
    }

    func testLinkedHistoricalTaskIdRemainsAvailableForStatus() throws {
        let linked = try incident(#","kind":"alert","task_id":"task-2","can_create_task":false"#)
        XCTAssertEqual(linked.repairTaskID, "task-2")
        XCTAssertEqual(linked.can_create_task, false)
    }

    func testOldSchemasStillDecodeWithoutAnUnlinkedSave() throws {
        let legacy = try incident("")
        XCTAssertEqual(legacy.repairTaskID, "alert-1")
        let unlinked = try incident(#","kind":"alert""#)
        XCTAssertNil(unlinked.repairTaskID)
    }

}
