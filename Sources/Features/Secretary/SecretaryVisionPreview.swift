import SwiftUI
import LiveKit

struct SecretaryVisionPreview: View {
    let session: SecretaryVisionSession
    var body: some View {
        if let track = session.track {
            VStack(alignment: .leading, spacing: TFSpacing.sm) {
                ZStack {
                    SwiftUIVideoView(track, layoutMode: .fit, mirrorMode: .off)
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
                if let frame = session.frames.latest {
                    Text(frame.objects.map(\.label).joined(separator: ", ")).tfText(.caption)
                        .lineLimit(2)
                }
            }
        }
    }
}
