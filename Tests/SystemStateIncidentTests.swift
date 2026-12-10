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
        XCTAssertTrue(alert.canCreateRepairTask)
        XCTAssertTrue(alert.opensCard)
        XCTAssertEqual(alert.description, "Подробности")
        XCTAssertEqual(alert.priority, 2)
    }

    func testLinkedTaskOpensInsteadOfDuplicateDraft() throws {
        let linked = try incident(#","kind":"alert","task_id":"task-2","can_create_task":false"#)
        XCTAssertEqual(linked.repairTaskID, "task-2")
        XCTAssertFalse(linked.canCreateRepairTask)
    }

    func testOldSchemasStillDecodeWithoutAnUnlinkedSave() throws {
        let legacy = try incident("")
        XCTAssertEqual(legacy.repairTaskID, "alert-1")
        let unlinked = try incident(#","kind":"alert""#)
        XCTAssertFalse(unlinked.opensCard)
    }

    func testCreationCarriesAlertIdOnlyForLinkedDraft() throws {
        let encoder = JSONEncoder()
        let normal = try JSONSerialization.jsonObject(with: encoder.encode(APIClient.NewTaskRequest(title: "Задача"))) as? [String: Any]
        let linked = try JSONSerialization.jsonObject(with: encoder.encode(APIClient.NewTaskRequest(title: "Сбой", systemAlertId: "alert-1"))) as? [String: Any]
        XCTAssertNil(normal?["system_alert_id"])
        XCTAssertEqual(linked?["system_alert_id"] as? String, "alert-1")
    }
}
