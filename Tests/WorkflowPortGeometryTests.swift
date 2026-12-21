import XCTest
@testable import TaskFlow

final class WorkflowPortGeometryTests: XCTestCase {
    func testConnectionsFollowRelativePosition() {
        let source = CGRect(x: 0, y: 0, width: 100, height: 100)
        let cases: [(CGRect, WorkflowPortGeometry.Side, WorkflowPortGeometry.Side)] = [
            (CGRect(x: 0, y: 200, width: 100, height: 100), .bottom, .top),
            (CGRect(x: 0, y: -200, width: 100, height: 100), .top, .bottom),
            (CGRect(x: 200, y: 0, width: 100, height: 100), .right, .left),
            (CGRect(x: -200, y: 0, width: 100, height: 100), .left, .right)
        ]
        for (target, from, to) in cases {
            let sides = WorkflowPortGeometry.sides(from: source, to: target)
            XCTAssertEqual(sides.0, from)
            XCTAssertEqual(sides.1, to)
        }
    }

    func testPortPointsUseEdges() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 80)
        XCTAssertEqual(WorkflowPortGeometry.point(on: rect, side: .top), CGPoint(x: 60, y: 20))
        XCTAssertEqual(WorkflowPortGeometry.point(on: rect, side: .right), CGPoint(x: 110, y: 60))
        XCTAssertEqual(WorkflowPortGeometry.point(on: rect, side: .bottom), CGPoint(x: 60, y: 100))
        XCTAssertEqual(WorkflowPortGeometry.point(on: rect, side: .left), CGPoint(x: 10, y: 60))
    }
}
