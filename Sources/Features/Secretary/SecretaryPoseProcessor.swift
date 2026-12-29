import Foundation
import CoreVideo
import ImageIO
import Vision

/// Vision requests run on the camera's local processing queue only, never on a language model.
final class SecretaryPoseProcessor {
    private let hands = VNDetectHumanHandPoseRequest()
    private let people = VNDetectHumanBodyPoseRequest()
    private let animals = VNDetectAnimalBodyPoseRequest()
    private var previous: [SecretaryPoseObservation] = []
    private var sequence = 0

    init() { hands.maximumHandCount = 2 }

    func process(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation, capturedAt: TimeInterval) -> SecretaryPoseSample {
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation, options: [:])
        var observations: [SecretaryPoseObservation] = []

        func analyze(kind: String, request: VNRequest, points: () -> [[SecretaryPoseJoint]]) -> SecretaryPoseRequestStatus {
            do {
                try handler.perform([request])
                let candidates = points()
                let before = observations.count
                for candidate in candidates { append(kind: kind, points: candidate, to: &observations) }
                return .init(observations: candidates.count, joints: candidates.reduce(0) { $0 + $1.count },
                             rendered: observations.count - before)
            } catch {
                return .init(observations: 0, joints: 0, rendered: 0, failed: true)
            }
        }

        let handStatus = analyze(kind: "hand", request: hands) {
            (hands.results ?? []).prefix(2).map { hand in Self.points(Self.handJoints) { try hand.recognizedPoint($0) } }
        }
        let bodyStatus = analyze(kind: "person", request: people) {
            (people.results ?? []).prefix(2).map { person in Self.points(Self.bodyJoints) { try person.recognizedPoint($0) } }
        }
        let animalStatus = analyze(kind: "animal", request: animals) {
            (animals.results ?? []).prefix(2).map { animal in Self.points(Self.animalJoints) { try animal.recognizedPoint($0) } }
        }
        previous = observations; sequence += 1
        let rotated = [.left,.right,.leftMirrored,.rightMirrored].contains(orientation)
        let size = SecretaryPoseGeometry.orientedSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer), quarterTurns: rotated ? 1 : 0)
        let frame = SecretaryPoseFrame(sequence: sequence, width: Int(size.width), height: Int(size.height), observations: observations)
        return .init(frame: frame, capturedAt: capturedAt, hands: handStatus, people: bodyStatus, animals: animalStatus)
    }

    private func append(kind: String, points: [SecretaryPoseJoint], to observations: inout [SecretaryPoseObservation]) {
        guard points.count >= 3 else { return }
        let prior = SecretaryPoseMath.match(current: points, candidates: previous.filter{ $0.kind == kind }.map(\.joints))
        observations.append(.init(kind:kind, gesture:kind == "hand" ? SecretaryPoseMath.gesture(points) : nil,
                                  motion:prior.flatMap{ SecretaryPoseMath.motion(current:points,previous:$0) },joints:points))
    }
    private static func points<Key>(_ keys:[(String,Key)], getter:(Key)throws->VNRecognizedPoint) -> [SecretaryPoseJoint] {
        keys.compactMap{ name,key in
            guard let p = try? getter(key), p.confidence >= 0.4 else { return nil }
            let joint = SecretaryPoseJoint(name:name,x:Double(p.location.x),y:1-Double(p.location.y),confidence:Double(p.confidence))
            return joint.valid ? joint : nil
        }
    }
    private static let handJoints: [(String,VNHumanHandPoseObservation.JointName)] = [
        ("wrist",.wrist),("thumbCMC",.thumbCMC),("thumbMP",.thumbMP),("thumbIP",.thumbIP),("thumbTip",.thumbTip),
        ("indexMCP",.indexMCP),("indexPIP",.indexPIP),("indexDIP",.indexDIP),("indexTip",.indexTip),
        ("middleMCP",.middleMCP),("middlePIP",.middlePIP),("middleDIP",.middleDIP),("middleTip",.middleTip),
        ("ringMCP",.ringMCP),("ringPIP",.ringPIP),("ringDIP",.ringDIP),("ringTip",.ringTip),
        ("littleMCP",.littleMCP),("littlePIP",.littlePIP),("littleDIP",.littleDIP),("littleTip",.littleTip)]
    private static let bodyJoints: [(String,VNHumanBodyPoseObservation.JointName)] = [
        ("nose",.nose),("neck",.neck),("root",.root),("leftShoulder",.leftShoulder),("rightShoulder",.rightShoulder),
        ("leftElbow",.leftElbow),("rightElbow",.rightElbow),("leftWrist",.leftWrist),("rightWrist",.rightWrist),
        ("leftHip",.leftHip),("rightHip",.rightHip),("leftKnee",.leftKnee),("rightKnee",.rightKnee),
        ("leftAnkle",.leftAnkle),("rightAnkle",.rightAnkle)]
    private static let animalJoints: [(String,VNAnimalBodyPoseObservation.JointName)] = [
        ("leftEarTop",.leftEarTop),("rightEarTop",.rightEarTop),("leftEarMiddle",.leftEarMiddle),("rightEarMiddle",.rightEarMiddle),
        ("leftEarBottom",.leftEarBottom),("rightEarBottom",.rightEarBottom),("leftEye",.leftEye),("rightEye",.rightEye),
        ("nose",.nose),("neck",.neck),("leftFrontElbow",.leftFrontElbow),("rightFrontElbow",.rightFrontElbow),
        ("leftFrontKnee",.leftFrontKnee),("rightFrontKnee",.rightFrontKnee),("leftFrontPaw",.leftFrontPaw),("rightFrontPaw",.rightFrontPaw),
        ("leftBackElbow",.leftBackElbow),("rightBackElbow",.rightBackElbow),("leftBackKnee",.leftBackKnee),("rightBackKnee",.rightBackKnee),
        ("leftBackPaw",.leftBackPaw),("rightBackPaw",.rightBackPaw),("tailTop",.tailTop),("tailMiddle",.tailMiddle),("tailBottom",.tailBottom)]
}
