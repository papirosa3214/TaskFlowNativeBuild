import Foundation

/// A display-only clock for an already laid-out piece of chat prose.
/// It stores only the recent glyphs; nothing waits on this clock except opacity.
struct ChatV1ProseTimeline {
    private static let spread: TimeInterval = 0.065
    private static let fade: TimeInterval = 0.09
    private static let tailLimit = 72

    private(set) var settledCount = 0
    private var starts: [TimeInterval] = []
    var waitingCount: Int { starts.count }

    mutating func observe(_ glyphCount: Int, at now: TimeInterval, animated: Bool = true) {
        let count = max(0, glyphCount)
        guard animated, count > 0 else {
            settledCount = count
            starts.removeAll(keepingCapacity: true)
            return
        }

        // Reflow or a corrected prefix can shorten the layout. Never replay
        // the surviving glyphs or keep clocks for a removed suffix.
        settledCount = min(settledCount, count)
        let extra = max(0, settledCount + starts.count - count)
        if extra > 0 { starts.removeLast(extra) }
        let completed = starts.prefix { now - $0 >= Self.fade }.count
        if completed > 0 {
            settledCount += completed
            starts.removeFirst(completed)
        }

        // A long burst must be immediately readable. Only its last few
        // glyphs are eligible for a stagger, regardless of provider speed.
        let cutoff = max(settledCount, count - Self.tailLimit)
        if cutoff > settledCount {
            starts.removeFirst(min(starts.count, cutoff - settledCount))
            settledCount = cutoff
        }

        let appended = count - settledCount - starts.count
        guard appended > 0 else { return }
        let deadline = now + Self.spread
        let first = min(deadline, max(now, (starts.last ?? now - 0.012) + 0.012))
        let step = min(0.012, (deadline - first) / Double(max(1, appended - 1)))
        for offset in 0..<appended {
            starts.append(first + Double(offset) * step)
        }
    }

    func opacity(of index: Int, at now: TimeInterval) -> Double {
        guard index >= settledCount else { return 1 }
        let pending = index - settledCount
        guard starts.indices.contains(pending) else { return 1 }
        let age = now - starts[pending]
        guard age >= 0 else { return 0 }
        let t = min(age / Self.fade, 1)
        return 0.28 + 0.72 * t * t * (3 - 2 * t)
    }
}
