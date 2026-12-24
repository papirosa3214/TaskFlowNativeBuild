import Foundation
import Observation

/// A display-only bookmark below the last line. Growth may consume part of
/// the reserve without moving the viewport. Only the user's gesture changes
/// whether the view follows new content.
@Observable
final class ChatV1ScrollFollower {
    static let step: CGFloat = 36
    static let reserve: CGFloat = 52
    static let reattachDistance: CGFloat = 56

    struct Sample: Equatable {
        let contentHeight, viewportHeight, offsetY, topInset, bottomInset: CGFloat

        var bottomExtent: CGFloat {
            max(0, contentHeight + topInset + bottomInset - viewportHeight)
        }

        var distance: CGFloat { max(0, bottomExtent - (offsetY + topInset)) }
        var isNearEnd: Bool { distance <= ChatV1ScrollFollower.reattachDistance }
    }

    @ObservationIgnored private var latest: Sample?
    @ObservationIgnored private var lastTarget: CGFloat?
    private var follows = true
    private var touched = false

    var canFollow: Bool { follows && !touched }

    /// Сколько осталось до конца ленты по последней геометрии. Нужно, когда
    /// панель над полем меняет высоту: сначала меняется inset, и только
    /// потом приходит новый sample — старое расстояние плюс прирост и есть
    /// «был ли владелец у конца до изменения».
    var distanceToEnd: CGFloat { latest?.distance ?? .greatestFiniteMagnitude }

    func observe(_ sample: Sample) -> Bool {
        let previous = latest
        latest = sample
        // Text reflow can make the answer shorter; it must not leave the
        // last requested coordinate above all future thresholds.
        if let target = lastTarget, sample.bottomExtent < target { lastTarget = sample.bottomExtent }
        guard let previous, canFollow,
              sample.bottomExtent > previous.bottomExtent, sample.distance >= Self.step,
              lastTarget.map({ sample.bottomExtent - $0 >= Self.step }) ?? true
        else { return false }

        // Geometry only decides when to move, not where. The screen scrolls
        // to the actual tail view rather than to an estimated point.
        lastTarget = sample.bottomExtent
        return true
    }

    func userScrollBegan() {
        touched = true
        follows = false
        lastTarget = nil
    }

    static func isNearEnd(estimated: Bool, endMarkerVisible: Bool) -> Bool {
        endMarkerVisible || estimated
    }

    /// A growing action list is not a user scrolling away. Keep the button
    /// hidden while following even if layout temporarily reports a gap.
    func showsDownButton(estimatedNearEnd: Bool, endMarkerVisible: Bool) -> Bool {
        !canFollow && !Self.isNearEnd(estimated: estimatedNearEnd, endMarkerVisible: endMarkerVisible)
    }

    func userScrollEnded(at sample: Sample, endMarkerVisible: Bool = false) {
        guard touched else { return }
        touched = false
        latest = sample
        follows = Self.isNearEnd(estimated: sample.isNearEnd, endMarkerVisible: endMarkerVisible)
    }

    /// Down button or the owner's new message. Keep following after the jump.
    func resume() {
        touched = false
        follows = true
        lastTarget = latest?.bottomExtent
    }
}

/// One outgoing turn, not a second feed. The missing part of the current
/// viewport is a temporary tail spacer, so native scrollTo(.top) can also
/// align the last row. Live text consumes that space before tail following.
struct ChatV1TurnAnchor {
    struct Measurement: Equatable, Sendable {
        let id: String
        let y: CGFloat
        var viewportY: CGFloat? = nil
    }

    private(set) var rowID: String?
    private(set) var positionRequest: String?
    private var localID: String?
    private(set) var viewport: CGFloat = 0
    private var rowTop: CGFloat?
    private var tailBottom: CGFloat?
    private var unmeasuredReserve: CGFloat?
    private var observedViewportY: CGFloat?
    private var positioned = false
    private var detached = false

    var spacerHeight: CGFloat {
        guard rowID != nil else { return 0 }
        // LazyVStack may not have laid out the outgoing ID or its tail yet.
        // Keep enough actual scroll range until alignment is measured.
        if !positioned && !detached { return viewport }
        if let rowTop, let tailBottom, tailBottom >= rowTop {
            return max(0, viewport - (tailBottom - rowTop))
        }
        return min(viewport, unmeasuredReserve ?? viewport)
    }

    var blocksTailFollow: Bool { rowID != nil && (!positioned || spacerHeight > 0) }

    mutating func updateViewport(_ height: CGFloat) {
        viewport = max(0, height)
        releaseIfFilled()
    }

    mutating func begin(_ id: String) {
        clear()
        localID = id
        rowID = id
    }

    mutating func requestPositionIfPresent(_ present: Bool) {
        guard present, !positioned, !detached, positionRequest == nil else { return }
        positionRequest = rowID
    }

    @discardableResult
    mutating func didPosition(_ id: String) -> Bool {
        guard positionRequest == id, rowID == id,
              let observedViewportY, abs(observedViewportY) <= 6 else { return false }
        positioned = true
        positionRequest = nil
        releaseIfFilled()
        return true
    }

    mutating func abandonPosition(_ id: String) {
        guard positionRequest == id, rowID == id else { return }
        clear()
    }

    mutating func accept(localID: String, savedID: String, queued: Bool) {
        guard self.localID == localID else { return }
        if queued { clear(); return }
        guard rowID != savedID else { return }
        // The socket may replace the local draft before its POST returns.
        // Transfer the top anchor only while the user is still in this turn.
        unmeasuredReserve = spacerHeight
        rowID = savedID
        positionRequest = nil
        rowTop = nil
        tailBottom = nil
        observedViewportY = nil
        positioned = detached
    }

    mutating func updateRowTop(_ measurement: Measurement) {
        guard rowID == measurement.id else { return }
        rowTop = measurement.y
        observedViewportY = measurement.viewportY
        releaseIfFilled()
    }

    /// A large streamed block can fill and exceed the reserve in one layout
    /// pass. Request one tail adjustment even if content geometry was observed
    /// before the reserve finished shrinking. The caller still honors drag.
    @discardableResult
    mutating func updateTailBottom(_ measurement: Measurement) -> Bool {
        guard rowID == measurement.id else { return false }
        let wasFollowingShortTurn = positioned && !detached && rowTop != nil && tailBottom != nil && spacerHeight > 0
        tailBottom = measurement.y
        let overflow = rowTop.map { max(0, measurement.y - $0 - viewport) } ?? 0
        releaseIfFilled()
        return wasFollowingShortTurn && rowID == nil && overflow >= ChatV1ScrollFollower.step
    }

    mutating func detachForUserScroll() {
        guard rowID != nil else { return }
        if !positioned { clear(); return }
        detached = true
        positionRequest = nil
    }

    mutating func clear() {
        localID = nil
        rowID = nil
        positionRequest = nil
        rowTop = nil
        tailBottom = nil
        unmeasuredReserve = nil
        observedViewportY = nil
        positioned = false
        detached = false
    }

    private mutating func releaseIfFilled() {
        // Once the real conversation fills the viewport, never recreate the
        // padding (or snap back to the owner) after a text reflow or receipt.
        if positioned, viewport > 0, rowTop != nil, tailBottom != nil, spacerHeight == 0 { clear() }
    }
}
