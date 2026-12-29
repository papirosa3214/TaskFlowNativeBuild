import SwiftUI
import LiveKit

struct SecretaryVisionPreview: View {
    let session: SecretaryVisionSession
    var body: some View {
        if let track = session.track {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                ZStack {
                    SwiftUIVideoView(track, layoutMode: .fit, mirrorMode: .off)
                    if let pose = session.pose { SecretaryPoseOverlay(frame: pose) }
                    if let frame = session.frames.latest {
                        GeometryReader { proxy in
                            let scale = min(proxy.size.width / CGFloat(frame.width), proxy.size.height / CGFloat(frame.height))
                            let width = CGFloat(frame.width) * scale, height = CGFloat(frame.height) * scale
                            let left = (proxy.size.width - width) / 2, top = (proxy.size.height - height) / 2
                            ForEach(Array(frame.objects.enumerated()), id: \.offset) { _, object in
                                Rectangle().stroke(Color.tfGreen, lineWidth: 2)
                                    .overlay(alignment: .topLeading) { Text(object.label).tfText(.caption).foregroundStyle(Color.tfGreen) }
                                    .frame(width: CGFloat(object.w) * width, height: CGFloat(object.h) * height)
                                    .position(x: left + CGFloat(object.x + object.w / 2) * width,
                                              y: top + CGFloat(object.y + object.h / 2) * height)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
                .accessibilityLabel("Предпросмотр локальной камеры")
                Text("Камера включена · локальный анализ").tfText(.caption).foregroundStyle(Color.tfSub)
                if let pose = session.pose, !pose.observations.isEmpty {
                    Text(pose.observations.map { Self.poseDescription($0) }.joined(separator: ", ")).tfText(.caption).lineLimit(2)
                }
                if let frame = session.frames.latest {
                    Text(frame.objects.map(\.label).joined(separator: ", ")).tfText(.caption)
                        .lineLimit(2)
                }
            }
        }
    }
    private static func poseDescription(_ pose: SecretaryPoseObservation) -> String {
        let kind = ["hand":"Кисть", "person":"Человек", "animal":"Животное"][pose.kind] ?? "Поза"
        let gesture = pose.gesture.flatMap { ["open_palm":"ладонь", "closed_fist":"кулак", "index_extended":"указательный палец", "pinch":"щипок"][$0] }
        let motion = pose.motion.flatMap { ["position_changed":"смещение в кадре", "pose_changed":"смена позы", "steady_in_frame":"стабильно в кадре"][$0] }
        return ([kind] + [gesture,motion].compactMap{$0}).joined(separator: " · ")
    }

}


private struct SecretaryPoseOverlay: View {
    let frame: SecretaryPoseFrame
    var body: some View {
        Canvas { context, size in
            guard frame.width > 0, frame.height > 0 else { return }
            let scale = min(size.width / CGFloat(frame.width), size.height / CGFloat(frame.height))
            let w = CGFloat(frame.width) * scale, h = CGFloat(frame.height) * scale
            let left = (size.width - w) / 2, top = (size.height - h) / 2
            func point(_ joint: SecretaryPoseJoint) -> CGPoint { CGPoint(x:left + CGFloat(joint.x) * w, y:top + CGFloat(joint.y) * h) }
            for pose in frame.observations {
                let points = Dictionary(pose.joints.map{($0.name,$0)}, uniquingKeysWith: { first,_ in first })
                var path = Path()
                for (a,b) in Self.edges(pose.kind) {
                    if let p = points[a], let q = points[b] { path.move(to:point(p));path.addLine(to:point(q)) }
                }
                context.stroke(path, with:.color(.tfGreen), lineWidth:2)
                for joint in pose.joints { let p = point(joint); context.fill(Path(ellipseIn:CGRect(x:p.x-2,y:p.y-2,width:4,height:4)),with:.color(.tfGreen)) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
    private static func edges(_ kind: String) -> [(String,String)] {
        if kind == "hand" {
            var fingers: [(String, String)] = []
            for prefix in ["index", "middle", "ring", "little"] {
                let mcp = prefix + "MCP", pip = prefix + "PIP"
                let dip = prefix + "DIP", tip = prefix + "Tip"
                fingers.append(contentsOf: [("wrist", mcp), (mcp, pip), (pip, dip), (dip, tip)])
            }
            return [("wrist","thumbCMC"),("thumbCMC","thumbMP"),("thumbMP","thumbIP"),("thumbIP","thumbTip")] + fingers
        }
        if kind == "person" { return [("nose","neck"),("neck","leftShoulder"),("neck","rightShoulder"),("leftShoulder","leftElbow"),("rightShoulder","rightElbow"),("leftElbow","leftWrist"),("rightElbow","rightWrist"),("neck","root"),("root","leftHip"),("root","rightHip"),("leftHip","leftKnee"),("rightHip","rightKnee"),("leftKnee","leftAnkle"),("rightKnee","rightAnkle")] }
        return [("nose","neck"),("leftEarTop","leftEarMiddle"),("leftEarMiddle","leftEarBottom"),("leftEarBottom","leftEye"),("leftEye","nose"),("rightEarTop","rightEarMiddle"),("rightEarMiddle","rightEarBottom"),("rightEarBottom","rightEye"),("rightEye","nose"),("neck","leftFrontElbow"),("neck","rightFrontElbow"),("leftFrontElbow","leftFrontKnee"),("rightFrontElbow","rightFrontKnee"),("leftFrontKnee","leftFrontPaw"),("rightFrontKnee","rightFrontPaw"),("neck","tailBottom"),("tailBottom","tailMiddle"),("tailMiddle","tailTop"),("tailBottom","leftBackElbow"),("tailBottom","rightBackElbow"),("leftBackElbow","leftBackKnee"),("rightBackElbow","rightBackKnee"),("leftBackKnee","leftBackPaw"),("rightBackKnee","rightBackPaw")]
    }
}
