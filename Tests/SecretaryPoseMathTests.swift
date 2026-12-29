import Foundation
#if !SECRETARY_POSE_STAND
import XCTest
@testable import TaskFlow
#endif
private enum PoseChecks {
    static func run() {
        func p(_ name: String, _ x: Double, _ y: Double) -> SecretaryPoseJoint { .init(name: name, x: x, y: y, confidence: 0.9) }
        let wrist = p("wrist", 0.5, 0.8)
        let fingers = ["index", "middle", "ring", "little"]
        let open = [wrist] + fingers.enumerated().flatMap { i, name in
            [p(name + "MCP", 0.35 + Double(i) * 0.1, 0.6), p(name + "PIP", 0.35 + Double(i) * 0.1, 0.4), p(name + "Tip", 0.35 + Double(i) * 0.1, 0.2)]
        }
        let fist = [wrist] + fingers.enumerated().flatMap { i, name in
            [p(name + "MCP", 0.35 + Double(i) * 0.1, 0.6), p(name + "PIP", 0.35 + Double(i) * 0.1, 0.45), p(name + "Tip", 0.35 + Double(i) * 0.1, 0.62)]
        }
        precondition(SecretaryPoseMath.gesture(open) == "open_palm")
        precondition(SecretaryPoseMath.gesture(fist) == "closed_fist")
        precondition(SecretaryPoseMath.gesture(Array(open.prefix(3))) == nil)
        let moved = open.map { p($0.name, $0.x + 0.04, $0.y) }
        precondition(SecretaryPoseMath.motion(current: open, previous: open) == "steady_in_frame")
        precondition(SecretaryPoseMath.motion(current: moved, previous: open) == "position_changed")
        precondition(SecretaryPoseMath.motion(current: fist, previous: open) == "pose_changed")
        precondition(SecretaryPoseMath.motion(current: open, previous: []) == nil)
        print("Pose geometry checks passed")
    }
}
#if SECRETARY_POSE_STAND
@main struct SecretaryPoseStand { static func main() { PoseChecks.run() } }
#else
final class SecretaryPoseMathTests: XCTestCase { func testGeometry() { PoseChecks.run() } }
#endif
