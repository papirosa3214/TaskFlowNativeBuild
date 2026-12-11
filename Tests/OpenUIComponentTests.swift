import Foundation
import XCTest
#if canImport(TaskFlow)
@testable import TaskFlow
#endif
final class OpenUIComponentTests: XCTestCase {
    private let fixture = #"{"type":"openui","version":1,"library":"intelligent","source_id":"abc","revision":0,"root":{"id":"root","name":"Input","props":{"value":"Москва","min":0,"required":true},"slots":{},"bindings":{"value":"$city"},"events":["change"]}}"#
    func testDecodesServerTreeWithoutLanguageParser() throws {
        let widget = try JSONDecoder().decode(OpenUIWidget.self, from: Data(fixture.utf8))
        XCTAssertEqual(widget.root.text("value"), "Москва")
        XCTAssertEqual(widget.root.bindings["value"], "$city")
        XCTAssertEqual(widget.root.number("min"), 0)
        XCTAssertEqual(widget.root.flag("required"), true)
        XCTAssertEqual(AgentComponentRegistry.kind(for: "openui")?.rawValue, "openui")
        XCTAssertTrue(AgentComponentRegistry.drawnWidgetKinds.contains(AgentComponentRegistry.kind(for: "openui")!))
    }
    func testF1OnlyRaceOverviewUsesFullscreenInChat() {
        func routesToOverview(_ library: String, _ nodes: [String]) throws -> Bool {
            let json: [String: Any] = ["type": "openui", "version": 1, "library": library, "source_id": "test", "revision": 2,
                "root": ["id": "root", "name": "Stack", "props": [:], "slots": ["children": nodes.enumerated().map {
                    ["id": String($0.offset), "name": $0.element, "props": [:]] as [String: Any]
                }]]]
            return try JSONDecoder().decode(OpenUIWidget.self, from: JSONSerialization.data(withJSONObject: json)).isF1RaceOverview
        }
        let charts = ["GapChart", "RaceTrace", "LapTimes", "StintBar", "ChampionshipProgress", "Sparkline"]
        XCTAssertFalse(try routesToOverview("f1", charts))
        XCTAssertFalse(try routesToOverview("f1", ["CircuitMap"] + charts))
        XCTAssertTrue(try routesToOverview("f1", ["Car3D", "CircuitMap"] + charts))
        XCTAssertFalse(try routesToOverview("dashboard", ["Car3D", "CircuitMap"]))
    }
    func testRejectsUnsupportedWireVersion() {
        XCTAssertThrowsError(try JSONDecoder().decode(OpenUIWidget.self, from: Data(fixture.replacingOccurrences(of: "\"version\":1", with: "\"version\":2").utf8)))
    }
    func testDraftAcknowledgementDoesNotEraseLaterTyping() {
        var drafts = OpenUIInputDrafts()
        let first = drafts.set(nodeID: "n", field: "value", value: "К")
        _ = drafts.set(nodeID: "n", field: "value", value: "Ка")
        drafts.acknowledge(through: first)
        XCTAssertEqual(drafts.value(nodeID: "n", field: "value"), "Ка")
        let last = drafts.next!
        drafts.acknowledge(through: last.sequence)
        XCTAssertNil(drafts.value(nodeID: "n", field: "value"))
    }
    func testQueueCoalescesOneFieldAndPreservesIndependentFields() {
        var drafts = OpenUIInputDrafts()
        _ = drafts.set(nodeID: "a", field: "value", value: "1")
        _ = drafts.set(nodeID: "b", field: "value", value: "2")
        _ = drafts.set(nodeID: "a", field: "value", value: "3")
        XCTAssertEqual(drafts.count, 2)
        XCTAssertEqual(drafts.next?.nodeID, "b")
    }
}
