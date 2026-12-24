import SwiftUI
import Observation

/// A cosmetic schedule for newly received characters. The full server text
/// is always laid out immediately; only the newest glyphs change opacity.
/// No token queue, new markdown parser, or delay to the server's response.
struct ChatV1RevealWave: Equatable, Sendable {
    static let fadeDuration: TimeInterval = 0.26
    static let maxLead: TimeInterval = 0.24
    static let glyphInterval: TimeInterval = 0.012
    static let maxTail = 180

    struct Band: Equatable, Sendable {
        let first: Int
        let end: Int
        let startsAt: Date
        let interval: TimeInterval
        var lastStart: Date { startsAt.addingTimeInterval(Double(end - first - 1) * interval) }
        var deadline: Date { lastStart.addingTimeInterval(ChatV1RevealWave.fadeDuration) }
    }

    private(set) var count = 0
    private var wasStreaming = false
    private var bands: [Band] = []
    var deadline: Date { bands.last?.deadline ?? .distantPast }
    var isTracking: Bool { wasStreaming || !bands.isEmpty }

    func advanced(to newCount: Int, streaming: Bool, animate: Bool, now: Date) -> Self {
        var next = self
        next.wasStreaming = streaming
        next.count = max(0, newCount)
        guard animate, newCount >= count else { return next.settled() }
        let lower = max(0, newCount - Self.maxTail)
        next.bands = next.bands.compactMap { band in
            guard band.deadline > now, band.end > lower else { return nil }
            guard band.first < lower else { return band }
            return Band(first: lower, end: band.end,
                        startsAt: band.startsAt.addingTimeInterval(Double(lower - band.first) * band.interval),
                        interval: band.interval)
        }
        guard newCount > count else { return next }
        guard streaming || wasStreaming else { return next.settled() }
        let first = max(count, lower)
        let previous = next.bands.last?.lastStart.addingTimeInterval(Self.glyphInterval) ?? now
        let start = min(now.addingTimeInterval(Self.maxLead), max(now, previous))
        let available = max(0, now.addingTimeInterval(Self.maxLead).timeIntervalSince(start))
        let spacing = min(Self.glyphInterval, available / Double(max(1, newCount - first - 1)))
        // Previous bands retain their own times. Bursts compress the new band
        // only, never restart an already visible character or add seconds of lag.
        next.bands.append(.init(first: first, end: newCount, startsAt: start, interval: spacing))
        return next
    }

    /// Re-entering a live thread displays the existing snapshot immediately.
    /// Animation starts only with characters received after this baseline.
    static func seeded(count: Int, streaming: Bool) -> Self {
        var wave = Self()
        wave.count = max(0, count)
        wave.wasStreaming = streaming
        return wave
    }

    func settled() -> Self {
        var next = self
        next.bands.removeAll()
        return next
    }

    func window(charactersAfter: Int, visibleLength: Int) -> ChatV1RevealWindow? {
        let end = max(0, count - max(0, charactersAfter))
        let start = max(0, end - max(0, visibleLength))
        let active = bands.filter { $0.first < end && $0.end > start }
        guard !active.isEmpty, end > start else { return nil }
        return .init(end: end, bands: active)
    }
}

/// The renderer maps the display suffix to the same schedule across prepared
/// paragraphs and the raw tail. Markdown delimiters are not rendered glyphs;
/// matching from the end avoids animating the entire prepared prefix again.
struct ChatV1RevealWindow: Equatable, Sendable {
    let end: Int
    let bands: [ChatV1RevealWave.Band]

    func firstUnsettledGlyph(glyphCount: Int, now: Date) -> Int {
        let first = bands.first { $0.deadline > now }?.first ?? end
        return min(glyphCount, max(0, first - (end - glyphCount)))
    }

    func opacity(at index: Int, glyphCount: Int, now: Date) -> Double {
        let position = end - glyphCount + index
        guard let band = bands.first(where: { $0.first <= position && position < $0.end }) else { return 1 }
        let date = band.startsAt.addingTimeInterval(Double(position - band.first) * band.interval)
        let t = min(1, max(0, now.timeIntervalSince(date) / ChatV1RevealWave.fadeDuration))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - Native drawing

/// One signal from TextRenderer when it actually submits a nonzero-opacity
/// glyph. Drawing may run outside the main actor; do not mutate SwiftUI state
/// or log there. The gate makes this a single dispatch, not one per frame.
@MainActor
@Observable
final class ChatV1GlyphDrawProbe {
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.withLock {
                guard !done else { return false }
                done = true
                return true
            }
        }
    }
    private nonisolated let gate = Gate()
    private(set) var drewGlyphAt: TimeInterval?
    var drewGlyph: Bool { drewGlyphAt != nil }

    nonisolated func submittedGlyph() {
        guard gate.claim() else { return }
        let timestamp = ProcessInfo.processInfo.systemUptime
        Task { @MainActor [weak self] in self?.drewGlyphAt = timestamp }
    }
}

private struct ChatV1GlyphDrawProbeKey: EnvironmentKey {
    static let defaultValue: ChatV1GlyphDrawProbe? = nil
}

extension EnvironmentValues {
    var chatV1GlyphDrawProbe: ChatV1GlyphDrawProbe? {
        get { self[ChatV1GlyphDrawProbeKey.self] }
        set { self[ChatV1GlyphDrawProbeKey.self] = newValue }
    }
}

private struct ChatV1GlyphRevealRenderer: TextRenderer {
    let window: ChatV1RevealWindow
    let now: Date
    let probe: ChatV1GlyphDrawProbe?

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let total = layout.reduce(0) { count, line in count + line.reduce(0) { $0 + $1.count } }
        let settled = window.firstUnsettledGlyph(glyphCount: total, now: now)
        var index = 0
        var submitted = false
        for line in layout {
            let length = line.reduce(0) { $0 + $1.count }
            // Stable lines are drawn in a single call, not glyph-by-glyph.
            if index + length <= settled {
                context.draw(line)
                if length > 0 { submitted = true }
                index += length
                continue
            }
            for run in line {
                for glyph in run {
                    let opacity = window.opacity(at: index, glyphCount: total, now: now)
                    index += 1
                    guard opacity > 0 else { continue }
                    var copy = context
                    copy.opacity = opacity
                    copy.draw(glyph)
                    submitted = true
                }
            }
        }
        if submitted { probe?.submittedGlyph() }
    }
}

private struct ChatV1RevealModifier: ViewModifier {
    let window: ChatV1RevealWindow
    @Environment(\.chatV1GlyphDrawProbe) private var probe

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            content.textRenderer(ChatV1GlyphRevealRenderer(window: window, now: context.date, probe: probe))
        }
    }
}

extension View {
    @ViewBuilder
    func chatV1Reveal(_ window: ChatV1RevealWindow?) -> some View {
        if let window {
            modifier(ChatV1RevealModifier(window: window))
        } else {
            self
        }
    }
}
