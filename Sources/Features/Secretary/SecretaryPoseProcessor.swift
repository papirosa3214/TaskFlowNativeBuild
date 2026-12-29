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

    func process(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> SecretaryPoseFrame {
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation, options: [:])
        var observations: [SecretaryPoseObservation] = []
        if (try? handler.perform([hands])) != nil {
            for hand in (hands.results ?? []).prefix(2) {
                let points = Self.points(Self.handJoints) { try hand.recognizedPoint($0) }
                append(kind: "hand", points: points, to: &observations)
            }
        }
        if (try? handler.perform([people])) != nil {
            for person in (people.results ?? []).prefix(2) {
                let points = Self.points(Self.bodyJoints) { try person.recognizedPoint($0) }
                append(kind: "person", points: points, to: &observations)
            }
        }
        if (try? handler.perform([animals])) != nil {
            for animal in (animals.results ?? []).prefix(2) {
                let points = Self.points(Self.animalJoints) { try animal.recognizedPoint($0) }
                append(kind: "animal", points: points, to: &observations)
            }
        }
        previous = observations; sequence += 1
        let rotated = [.left,.right,.leftMirrored,.rightMirrored].contains(orientation)
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        return SecretaryPoseFrame(sequence: sequence, width: rotated ? h : w, height: rotated ? w : h, observations: observations)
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
