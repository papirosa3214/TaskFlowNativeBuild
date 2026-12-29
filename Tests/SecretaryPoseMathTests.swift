import Foundation
import CoreGraphics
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
        let landscape = SecretaryPoseGeometry.orientedSize(width: 1280, height: 720, quarterTurns: 0)
        let portrait = SecretaryPoseGeometry.orientedSize(width: 1280, height: 720, quarterTurns: 1)
        precondition(landscape == CGSize(width: 1280, height: 720))
        precondition(portrait == CGSize(width: 720, height: 1280))
        precondition(SecretaryPoseGeometry.orientedSize(width: 1280, height: 720, quarterTurns: 3) == portrait)
        precondition(SecretaryPoseGeometry.orientedSize(width: 1280, height: 720, quarterTurns: 2) == landscape)
        let fit = SecretaryPoseGeometry.aspectFit(image: portrait, canvas: CGSize(width: 320, height: 240))!
        precondition(fit == CGRect(x: 92.5, y: 0, width: 135, height: 240))
        precondition(SecretaryPoseGeometry.point(x: 0.5, y: 0.25, in: fit) == CGPoint(x: 160, y: 60))
        precondition(SecretaryPoseGeometry.aspectFit(image: .zero, canvas: CGSize(width: 320, height: 240)) == nil)
        precondition(abs(SecretaryPoseGeometry.diagnosticsHeight(availableHeight: 450, expanded: false) - 126) < 0.001)
        precondition(SecretaryPoseGeometry.diagnosticsHeight(availableHeight: 450, expanded: true) == 0)
        precondition(SecretaryPoseGeometry.diagnosticsHeight(availableHeight: 160, expanded: false) > 44.7 && SecretaryPoseGeometry.diagnosticsHeight(availableHeight: 160, expanded: false) < 44.9)
        let missing = SecretaryPoseRequestStatus(observations: 0, joints: 0, rendered: 0)
        let sparse = SecretaryPoseRequestStatus(observations: 1, joints: 2, rendered: 0)
        let detected = SecretaryPoseRequestStatus(observations: 1, joints: 13, rendered: 1)
        let failed = SecretaryPoseRequestStatus(observations: 0, joints: 0, rendered: 0, failed: true)
        precondition(missing.state == .empty)
        precondition(sparse.state == .insufficient)
        precondition(detected.state == .detected)
        precondition(failed.state == .failed)
        let sample = SecretaryPoseSample(frame: .init(sequence: 1, width: 720, height: 1280, observations: [.init(kind: "hand", gesture: "open_palm", motion: nil, joints: open)]), capturedAt: 100, hands: detected, people: missing, animals: failed)
        precondition(sample.isFresh(at: 101))
        precondition(!sample.isFresh(at: 103))
        precondition(!sample.isFresh(at: 99))
        let emptyFrame = SecretaryPoseSample(frame: .init(sequence: 2, width: 720, height: 1280, observations: []), capturedAt: 101, hands: missing, people: missing, animals: missing)
        precondition(emptyFrame.isFresh(at: 101.5) && emptyFrame.frame?.observations.isEmpty == true)
        let noBuffer = SecretaryPoseSample(frame: nil, capturedAt: 102, hands: missing, people: missing, animals: missing)
        precondition(noBuffer.isFresh(at: 102.5) && noBuffer.frame == nil)
        let wire = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(sample.frame!)) as! [String: Any]
        precondition(Set(wire.keys) == Set(["sequence", "width", "height", "observations"]))
        print("Pose geometry and diagnostic checks passed")
    }
}
#if SECRETARY_POSE_STAND
@main struct SecretaryPoseStand { static func main() { PoseChecks.run() } }
#else
final class SecretaryPoseMathTests: XCTestCase { func testGeometry() { PoseChecks.run() } }
#endif
