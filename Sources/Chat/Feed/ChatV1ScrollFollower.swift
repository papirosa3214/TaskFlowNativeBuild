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

        var bottomExtent: CGFloat {
            max(0, contentHeight + topInset + bottomInset - viewportHeight)
        }

        var distance: CGFloat { max(0, bottomExtent - (offsetY + topInset)) }
        var isNearEnd: Bool { distance <= ChatV1ScrollFollower.reattachDistance }
    }

    private var latest: Sample?
    private var lastTarget: CGFloat?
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

    /// Куда по вертикали встаёт строка владельца, когда открылась клавиатура:
    /// чуть выше середины. Ниже — строка уедет под клавиатуру, выше — над ней
    /// останется пустая полоса.
    static let keyboardAnchorFraction: CGFloat = 0.4

    /// Ленту поставили не на конец (например, на строку владельца при
    /// открытии клавиатуры): дальше она не должна сама уезжать за новым
    /// текстом, пока владелец не вернётся к концу жестом.
    func hold() {
        touched = false
        follows = false
        lastTarget = nil
    }

    func userScrollBegan() {
        touched = true
        follows = false
        lastTarget = nil
    }

    static func isNearEnd(estimated: Bool, endMarkerVisible: Bool) -> Bool {
        endMarkerVisible || estimated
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
