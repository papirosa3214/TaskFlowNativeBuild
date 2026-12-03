import CoreGraphics
import Foundation

/// Same bounds are used for rendering, highlighting and the release decision.
public enum ChatComposerGesture {
    public static let holdThreshold: TimeInterval = 0.35
    public static let choiceWidth: CGFloat = 192
    public static let choiceHeight: CGFloat = 96
    public static let choiceGap: CGFloat = 8
    public enum Decision: Equatable { case tap, holdDictation, call, cancel }
    public static func choiceRect(call: Bool, buttonSize: CGFloat = 50, leading: Bool = false) -> CGRect {
        CGRect(x: leading ? 4 : buttonSize - choiceWidth + 4,
               y: -choiceGap - choiceHeight + 4 + (call ? 0 : 44),
               width: choiceWidth - 8, height: 44)
    }
    public static func release(held: TimeInterval, location: CGPoint,
                               choiceWasEnabled: Bool, choiceIsEnabled: Bool,
                               buttonSize: CGFloat = 50, leading: Bool = false) -> Decision {
        guard held.isFinite, held >= 0, location.x.isFinite, location.y.isFinite else { return .cancel }
        if choiceWasEnabled && !choiceIsEnabled { return .cancel }
        let inside = CGRect(x: 0, y: 0, width: buttonSize, height: buttonSize).contains(location)
        if held < holdThreshold { return inside ? .tap : .cancel }
        if choiceWasEnabled && choiceIsEnabled {
            if choiceRect(call: true, buttonSize: buttonSize, leading: leading).contains(location) { return .call }
            if choiceRect(call: false, buttonSize: buttonSize, leading: leading).contains(location) { return .holdDictation }
            return .cancel
        }
        return inside ? .holdDictation : .cancel
    }
}

/// The plus is either a tap or one hold; dragging away cancels both.
public enum ChatComposerPressGesture {
    public static let holdThreshold: TimeInterval = 0.45
    public enum Decision: Equatable { case tap, hold, cancel }
    public static func decide(held: TimeInterval, movement: CGFloat = 0) -> Decision {
        guard held.isFinite, held >= 0, movement.isFinite, movement <= 12 else { return .cancel }
        return held >= holdThreshold ? .hold : .tap
    }
}
