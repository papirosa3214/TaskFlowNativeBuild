import Foundation

/// A display-only bookmark below the last line. Growth may consume part of
/// the reserve without moving the viewport. Only the user's gesture changes
/// whether the view follows new content.
final class ChatV1ScrollFollower {
    static let step: CGFloat = 36
    static let reserve: CGFloat = 52
    static let reattachDistance: CGFloat = 56

    struct Sample: Equatable {
        let contentHeight, viewportHeight, offsetY, topInset, bottomInset: CGFloat

        private var maximumOffset: CGFloat {
            max(-topInset, contentHeight + bottomInset - viewportHeight)
        }

        var distance: CGFloat { max(0, maximumOffset - offsetY) }
        /// ScrollPosition's content coordinates start at zero, outside insets.
        var targetY: CGFloat { maximumOffset + topInset }
        var isNearEnd: Bool { distance <= ChatV1ScrollFollower.reattachDistance }
    }

    private var latest: Sample?
    private var lastTarget: CGFloat?
    private var follows = true
    private var touched = false

    func observe(_ sample: Sample) -> CGFloat? {
        let previous = latest
        latest = sample
        // Text reflow can make the answer shorter; it must not leave the
        // last requested coordinate above all future thresholds.
        if let target = lastTarget, sample.targetY < target { lastTarget = sample.targetY }
        guard let previous, follows, !touched,
              sample.targetY > previous.targetY, sample.distance >= Self.step,
              lastTarget.map({ sample.targetY - $0 >= Self.step }) ?? true
        else { return nil }

        // Consume a full band. Observing the animation's offsets does not
        // issue another request, and chars within this band do not retarget.
        lastTarget = sample.targetY
        return sample.targetY
    }

    func userScrollBegan() {
        touched = true
        follows = false
        lastTarget = nil
    }

    func userScrollEnded(at sample: Sample) {
        guard touched else { return }
        touched = false
        latest = sample
        follows = sample.isNearEnd
    }

    /// Down button or the owner's new message. An explicit action gets an
    /// absolute offset, not a persistent edge pin that would snap on growth.
    func resume() -> CGFloat? {
        touched = false
        follows = true
        lastTarget = latest?.targetY
        return latest?.targetY
    }
}
