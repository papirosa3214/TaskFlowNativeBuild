import SwiftUI
import LiveKit

struct SecretaryVisionPreview: View {
    let session: SecretaryVisionSession
    @State private var expanded = false
    var body: some View {
        if let track = session.track {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let sample = session.pose
                let fresh = sample?.isFresh(at: ProcessInfo.processInfo.systemUptime) == true
                GeometryReader { proxy in
                    let detailsHeight = SecretaryPoseGeometry.diagnosticsHeight(availableHeight: proxy.size.height, expanded: expanded)
                    VStack(alignment: .leading, spacing: TFSpacing.xs) {
                        ZStack {
                            SwiftUIVideoView(track, layoutMode: .fit, mirrorMode: .off)
                            if let frame = session.frames.latest {
                                GeometryReader { proxy in
                                    if let fit = SecretaryPoseGeometry.aspectFit(image: CGSize(width: CGFloat(frame.width), height: CGFloat(frame.height)), canvas: proxy.size) {
                                        ForEach(Array(frame.objects.enumerated()), id: \.offset) { _, object in
                                            Rectangle().stroke(Color.tfGreen, lineWidth: 2)
                                                .overlay(alignment: .topLeading) { Text(object.label).tfText(.caption).foregroundStyle(Color.tfGreen) }
                                                .frame(width: CGFloat(object.w) * fit.width, height: CGFloat(object.h) * fit.height)
                                                .position(SecretaryPoseGeometry.point(x: object.x + object.w / 2, y: object.y + object.h / 2, in: fit))
                                        }
                                    }
                                }.allowsHitTesting(false)
                            }
                            // Above the object boxes so fingers and joints cannot be hidden behind them.
                            if fresh, let pose = sample?.frame { SecretaryPoseOverlay(frame: pose) }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .accessibilityLabel("Предпросмотр локальной камеры")
                        .overlay(alignment: .topTrailing) {
                            Button {
                                expanded.toggle()
                            } label: {
                                Image(systemName: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                    .frame(width: 44, height: 44)
                                    .foregroundStyle(.white)
                                    .background(.black.opacity(0.75), in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(expanded ? "Свернуть предпросмотр камеры" : "Развернуть предпросмотр камеры")
                            .accessibilityIdentifier("voice.vision.expand")
                        }
                        .overlay(alignment: .bottomLeading) {
                            if expanded {
                                Text(expandedStatus(sample, fresh: fresh))
                                    .tfText(.caption)
                                    .foregroundStyle(.white)
                                    .padding(TFSpacing.xs)
                                    .background(.black.opacity(0.75))
                                    .allowsHitTesting(false)
                            }
                        }
                        if !expanded {
                            ScrollView {
                                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                                    Text("Рамки — предметы · жёлтым — скелет и пальцы")
                                        .tfText(.caption).foregroundStyle(Color.tfSub)
                                    poseStatus(sample, fresh: fresh)
                                    if fresh, let pose = sample?.frame, !pose.observations.isEmpty {
                                        Text(pose.observations.map { Self.poseDescription($0) }.joined(separator: ", ")).tfText(.caption).lineLimit(2)
                                    }
                                    if let frame = session.frames.latest {
                                        Text(frame.objects.map(\.label).joined(separator: ", ")).tfText(.caption).lineLimit(2)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(height: detailsHeight)
                        }
                    }
                }
            }
        }
    }

    private func expandedStatus(_ sample: SecretaryPoseSample?, fresh: Bool) -> String {
        guard let sample else { return "Vision: ожидание кадра" }
        guard fresh else { return "Vision: нет свежих кадров" }
        guard sample.frame != nil else { return "Vision: кадр недоступен" }
        let statuses = [sample.hands, sample.people, sample.animals]
        let joints = statuses.reduce(0) { $0 + $1.joints }
        let count = statuses.reduce(0) { $0 + $1.rendered }
        let errors = statuses.filter { $0.failed }.count
        return "Скелеты: \(count) · точек \(joints)" + (errors == 0 ? "" : " · ошибок \(errors)")
    }

    @ViewBuilder private func poseStatus(_ sample: SecretaryPoseSample?, fresh: Bool) -> some View {
        if let sample {
            if !fresh {
                Text("Скелет: нет свежих кадров Vision").tfText(.caption).foregroundStyle(Color.tfSub)
            } else if sample.frame == nil {
                Text("Скелет: кадр камеры недоступен для Vision").tfText(.caption).foregroundStyle(Color.tfSub)
            } else {
                VStack(alignment: .leading, spacing: TFSpacing.xs) {
                    statusRow("Кисти", sample.hands)
                    statusRow("Люди", sample.people)
                    statusRow("Кошки и собаки", sample.animals)
                }
            }
        } else {
            Text("Скелет: ожидание первого кадра Vision").tfText(.caption).foregroundStyle(Color.tfSub)
        }
    }

    private func statusRow(_ title: String, _ status: SecretaryPoseRequestStatus) -> some View {
        let detail: String
        switch status.state {
        case .failed: detail = "ошибка Vision"
        case .empty: detail = "не найдено"
        case .insufficient: detail = "мало уверенных точек"
        case .detected: detail = "скелет: \(status.rendered)"
        }
        return Text("\(title): \(detail) · набл. \(status.observations) · точек \(status.joints)")
            .tfText(.caption).foregroundStyle(status.state == .detected ? Color.tfYellow : Color.tfSub)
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
            guard let fit = SecretaryPoseGeometry.aspectFit(image: CGSize(width: CGFloat(frame.width), height: CGFloat(frame.height)), canvas: size) else { return }
            func point(_ joint: SecretaryPoseJoint) -> CGPoint {
                SecretaryPoseGeometry.point(x: joint.x, y: joint.y, in: fit)
            }
            for pose in frame.observations {
                let points = Dictionary(pose.joints.map{($0.name,$0)}, uniquingKeysWith: { first,_ in first })
                var path = Path()
                for (a,b) in Self.edges(pose.kind) {
                    if let p = points[a], let q = points[b] { path.move(to:point(p));path.addLine(to:point(q)) }
                }
                context.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                context.stroke(path, with: .color(.tfYellow), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                for joint in pose.joints {
                    let p = point(joint)
                    let dot = Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
                    context.fill(dot, with: .color(.tfYellow))
                    context.stroke(dot, with: .color(.black), lineWidth: 1.5)
                }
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
