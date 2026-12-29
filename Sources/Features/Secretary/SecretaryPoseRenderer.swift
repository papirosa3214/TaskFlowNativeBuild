import Foundation
import CoreGraphics
import ImageIO
import LiveKit

/// Process at most one frame at a time, at up to 2 Hz; never retain an unbounded queue.
final class SecretaryPoseRenderer: NSObject, VideoRenderer, @unchecked Sendable {
    private let queue = DispatchQueue(label: "taskflow.vision.pose", qos: .userInitiated)
    private let lock = NSLock()
    private var active = true
    private var busy = false
    private var lastStart: UInt64 = 0
    private let processor = SecretaryPoseProcessor()
    private let deliver: @Sendable (SecretaryPoseSample) -> Void

    init(deliver: @escaping @Sendable (SecretaryPoseSample) -> Void) { self.deliver = deliver }
    @MainActor var isAdaptiveStreamEnabled: Bool { false }
    @MainActor var adaptiveStreamSize: CGSize { .zero }
    func stop() { lock.withLock { active = false } }

    nonisolated func render(frame: VideoFrame) {
        let now = DispatchTime.now().uptimeNanoseconds
        let accepted = lock.withLock {
            guard active, !busy, now - lastStart >= 500_000_000 else { return false }
            busy = true; lastStart = now; return true
        }
        guard accepted else { return }
        let capturedAt = ProcessInfo.processInfo.systemUptime
        queue.async { [self] in
            defer { lock.withLock { busy = false } }
            guard lock.withLock({ active }) else { return }
            let buffer = (frame.buffer as? CVPixelVideoBuffer)?.pixelBuffer ?? (frame.buffer as? I420VideoBuffer)?.toPixelBuffer()
            guard let buffer else {
                let unavailable = SecretaryPoseRequestStatus(observations: 0, joints: 0, rendered: 0)
                if lock.withLock({ active }) {
                    deliver(.init(frame: nil, capturedAt: capturedAt, hands: unavailable, people: unavailable, animals: unavailable))
                }
                return
            }
            let orientation: CGImagePropertyOrientation
            switch frame.rotation {
            case ._0: orientation = .up
            case ._90: orientation = .right
            case ._180: orientation = .down
            case ._270: orientation = .left
            }
            let result = processor.process(buffer, orientation: orientation, capturedAt: capturedAt)
            if lock.withLock({ active }) { deliver(result) }
        }
    }
}
