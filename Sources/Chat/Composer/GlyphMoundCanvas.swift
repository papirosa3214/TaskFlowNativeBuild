import SwiftUI
import UIKit

extension GlyphWordLayout {
    static func frames(for words: [String], width: CGFloat) -> [CGRect] {
        let font = UIFont.systemFont(ofSize: fontSize)
        return frames(widths: words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }, width: width)
    }
}

/// Разметка готова до кадра; проявляются только новые слова.
struct GlyphWordsView: View, Equatable {
    let text: String
    let words: [String]
    let frames: [CGRect]
    let width: CGFloat
    var flights: [MoundWord] = []
    var baseWordCount = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(words.indices, id: \.self) { index in
                let slot = index - baseWordCount
                let flight = flights.indices.contains(slot) && flights[slot].id == slot ? flights[slot] : nil
                GlyphRevealedWord(word: words[index], frame: frames[index], flight: flight)
                    .equatable()
            }
        }
        .frame(width: width, height: max(GlyphWordLayout.lineHeight, frames.last?.maxY ?? 0), alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Native text layout is retained. An impacted glyph blooms softly, then
/// becomes sharp; settled lines are drawn in one call, without blur.
private struct GlyphWordRevealRenderer: TextRenderer {
    var elapsed: TimeInterval
    var displayPadding: EdgeInsets { .init(top: 4, leading: 4, bottom: 4, trailing: 4) }

    var animatableData: Double {
        get { elapsed }
        set { elapsed = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if elapsed >= GlyphFlight.fadeDuration {
            for line in layout { context.draw(line) }
            return
        }
        let total = layout.reduce(0) { count, line in count + line.reduce(0) { $0 + $1.count } }
        var index = 0
        for line in layout {
            for run in line {
                for glyph in run {
                    let appearance = GlyphFlight.letterAppearance(elapsed: elapsed, index: index, count: total)
                    index += 1
                    guard appearance.opacity > 0 else { continue }
                    var copy = context
                    copy.opacity *= appearance.opacity
                    if appearance.blur > 0.08 {
                        copy.addFilter(.blur(radius: CGFloat(appearance.blur)))
                    }
                    copy.draw(glyph)
                }
            }
        }
    }
}

private struct GlyphRevealedWord: View, Equatable {
    let word: String
    let frame: CGRect
    let flight: MoundWord?
    @State private var revealBirth: Date?
    @State private var revealElapsed: TimeInterval = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.word == rhs.word && lhs.frame == rhs.frame && lhs.flight == rhs.flight
    }

    var body: some View {
        let settled = flight.map { GlyphFlight.revealTiming(age: Date().timeIntervalSince($0.born)).fade == 0 } ?? true
        let elapsed = reduceMotion || settled ? GlyphFlight.fadeDuration
            : (revealBirth == flight?.born ? revealElapsed : 0)
        Text(word)
            .tfTypeFont(size: GlyphWordLayout.fontSize, weight: .regular)
            .foregroundStyle(Color.tfText)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .textRenderer(GlyphWordRevealRenderer(elapsed: elapsed))
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
            .task(id: flight?.born) {
                guard let flight, !reduceMotion else { return }
                let timing = GlyphFlight.revealTiming(age: Date().timeIntervalSince(flight.born))
                revealBirth = flight.born
                revealElapsed = GlyphFlight.fadeDuration - timing.fade
                if timing.fade == 0 { return }
                if timing.delay > 0 {
                    do { try await Task.sleep(for: .seconds(timing.delay)) }
                    catch { return }
                }
                guard !Task.isCancelled else { return }
                let remaining = GlyphFlight.revealTiming(age: Date().timeIntervalSince(flight.born)).fade
                revealElapsed = GlyphFlight.fadeDuration - remaining
                if remaining > 0, !reduceMotion {
                    // One finite native animation per new word, not a second
                    // TimelineView and not a separate view for every letter.
                    withAnimation(.linear(duration: remaining)) {
                        revealElapsed = GlyphFlight.fadeDuration
                    }
                } else { revealElapsed = GlyphFlight.fadeDuration }
            }
    }
}

/// Постоянный символ Canvas: Text создаётся один раз, не для каждой клетки.
private struct GlyphMoundSymbol: View, Equatable {
    let character: Character
    var body: some View {
        Text(String(character))
            .font(.system(size: GlyphMoundStyle.fontSize, weight: .medium, design: .monospaced)) // design-system-guard: ignore — глиф это текстура, не текст
            .foregroundStyle(.white)
    }
}

/// Фаза распознавания: холм поднимается на «слушаю» и сохраняет высоту на «разбираю».
enum MoundPhase {
    case idle
    /// Микрофон ещё не пишет: грузится модель. Холма нет — незачем врать.
    case preparing
    case listening
    case thinking
}

/// Слово, которое уже напечатано в поле и в которое летят частицы.
struct MoundWord: Identifiable, Equatable {
    let id: Int
    let text: String
    let born: Date
    var sourceLevel: Double = 0.5
    var sourceEnvelope: Double? = nil
}

/// Холм-куча символов, из которой в строку ввода сыпятся частицы.
struct GlyphMoundCanvas: View {
    let words: [MoundWord]
    let phase: MoundPhase
    /// Прямоугольники того же текстового слоя; на каждом кадре текст не измеряем.
    let wordFrames: [CGRect]
    var scrollOffset: CGFloat = 0
    let textViewport: CGRect
    let moundFrame: CGRect
    var baseWordCount: Int = 0
    let takeStart: Date?
    let phaseStart: Date?

    @State private var grid = GlyphMoundGrid(width: 0)
    @State private var lastListeningLevel: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let loudness = phase == .listening ? min(1, max(0, DictationEngine.shared.currentLevel)) : lastListeningLevel
        let preparedGrid = grid
        TimelineView(.animation(minimumInterval: 1.0 / 60.0,
                                paused: reduceMotion || phase == .preparing || phase == .idle)) { timeline in
            Canvas(rendersAsynchronously: true) { context, size in
                let now = reduceMotion ? (takeStart ?? timeline.date).addingTimeInterval(1) : timeline.date
                draw(&context, size, now: now, grid: preparedGrid, loudness: loudness)
            } symbols: {
                ForEach(GlyphMoundStyle.characters.indices, id: \.self) { index in
                    GlyphMoundSymbol(character: GlyphMoundStyle.characters[index]).equatable().tag(index)
                }
            }
        }
        .onChange(of: loudness, initial: true) { _, value in
            if phase == .listening { lastListeningLevel = value }
        }
        .onChange(of: moundFrame.width, initial: true) { _, width in grid = GlyphMoundGrid(width: width) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func elapsed(_ now: Date) -> Double {
        guard let takeStart else { return 0 }
        return max(0, now.timeIntervalSince(takeStart))
    }

    private func envelope(_ now: Date) -> Double {
        let t = elapsed(now)
        switch phase {
        case .idle, .preparing:
            return 0
        case .listening:
            return GlyphFlight.moundEnvelope(age: t)
        case .thinking:
            let since = phaseStart.map { max(0, now.timeIntervalSince($0)) } ?? 1
            return GlyphFlight.moundEnvelope(age: t, thinkingAge: since)
        }
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, now: Date, grid: GlyphMoundGrid, loudness: Double) {
        let env = envelope(now)
        guard size.width > 8 else { return }
        let t = elapsed(now)
        let base = moundFrame.maxY
        if env > 0.005, moundFrame.width > 0 {
            var moundContext = context
            moundContext.clip(to: Path(moundFrame))
            moundContext.translateBy(x: moundFrame.minX, y: moundFrame.minY)
            drawMound(&moundContext, moundFrame.size, t: t, env: env, base: moundFrame.height, grid: grid, loudness: loudness)
        }
        if !reduceMotion {
            drawParticles(&context, size, t: t, env: env, base: base, now: now)
        }
    }

    private func drawMound(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double,
                           base: CGFloat, grid: GlyphMoundGrid, loudness: Double) {
        let w = size.width
        let centre = moundCentre(w, t)
        let sinTime = sin(t * 1.6), cosTime = cos(t * 1.6)
        let symbols = GlyphMoundStyle.characters.indices.map { context.resolveSymbol(id: $0) }
        let initialOpacity = context.opacity

        for column in grid.columns {
            let height = moundHeight(column.x, w, t, env, loudness: loudness)
            let floor = env * exp(-pow((column.x - centre) / (w * 0.33), 8))
            for (row, cell) in column.cells.enumerated() {
                let d = height - cell.y
                var lv = d > 0 ? clamp01(d / (28 * max(0.45, env)) + 0.3) : -1
                if row == 0, floor > 0.2 { lv = max(lv, 0.18 + 0.3 * floor) }
                guard lv >= 0 || (d > -12 && abs(column.x - centre) < w * 0.34) else { continue }
                if lv < 0 {
                    guard cell.showsHalo else { continue }
                    lv = 0.08
                }
                let breathe = 0.5 + 0.5 * (sinTime * cell.cosPhase + cosTime * cell.sinPhase)
                let alpha = (0.20 + 0.72 * lv) * (0.82 + 0.18 * breathe) * min(1, env * 3)
                guard let symbol = symbols[cell.glyphIndex(level: lv)] else { continue }
                context.opacity = initialOpacity * alpha
                context.draw(symbol, at: CGPoint(x: column.x, y: base - cell.y + 2), anchor: .center)
            }
        }
        context.opacity = initialOpacity
    }

    private func drawParticles(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double, base: CGFloat, now: Date) {
        let w = moundFrame.width
        guard w > 0 else { return }

        let rects = wordFrames

        for word in words {
            let slot = baseWordCount + word.id
            guard slot < rects.count else { continue }
            let age = now.timeIntervalSince(word.born)
            guard age >= 0, age < GlyphFlight.duration + 0.18 else { continue }
            let rect = GlyphComposerGeometry.visibleWordFrame(rects[slot], scrollOffset: scrollOffset)
            guard GlyphComposerGeometry.flightTargetIsVisible(rect, viewport: textViewport) else { continue }
            let glyphCount = word.text.count
            let count = GlyphParticleFlight.count(for: glyphCount)
            for k in 0..<count {
                let seed = Double(word.id * 137 + k)
                let r1 = noise(seed, 1), r2 = noise(seed, 2), r3 = noise(seed, 3), r4 = noise(seed, 4)
                let flight = GlyphParticleFlight(index: k, count: count, glyphCount: glyphCount,
                                                 jitter: r1, speed: r2)
                guard let sample = flight.sample(at: age) else { continue }

                // A compact volley leaves the crest. The faint short tail
                // exists only during flight; nothing sticks to the baseline.
                let launchTime = max(0, t - age + flight.launch)
                let localStartX = moundCentre(w, launchTime) + (r3 - 0.5) * w * 0.18
                let startX = moundFrame.minX + localStartX
                let thinkingAge = phase == .thinking
                    ? phaseStart.map { max(0, launchTime - $0.timeIntervalSince(takeStart ?? $0)) } : nil
                let launchEnv = max(word.sourceEnvelope ?? 0,
                                    GlyphFlight.moundEnvelope(age: launchTime, thinkingAge: thinkingAge))
                let startY = base - moundHeight(localStartX, w, launchTime, launchEnv, loudness: word.sourceLevel)
                    + GlyphMoundStyle.rowHeight
                let targetJitter = (r2 - 0.5) * min(2, rect.width / CGFloat(max(1, count)))
                let endX = min(rect.maxX, max(rect.minX, rect.minX + CGFloat(flight.targetFraction) * rect.width + targetJitter))
                let endY = rect.midY + (r4 - 0.5) * rect.height * 0.48
                let cX = (startX + endX) / 2 + (r2 - 0.5) * 38
                let cY = min(startY, endY) - 6 - r3 * 18
                let point = bezier(CGPoint(x: startX, y: startY),
                                   CGPoint(x: cX, y: cY),
                                   CGPoint(x: endX, y: endY),
                                   sample.progress)
                let size = CGFloat(0.95 + r4 * 0.85)
                if sample.progress > 0.06, sample.progress < 1 {
                    let behind = bezier(CGPoint(x: startX, y: startY),
                                        CGPoint(x: cX, y: cY),
                                        CGPoint(x: endX, y: endY),
                                        max(0, sample.progress - 0.06))
                    var streak = Path()
                    streak.move(to: behind)
                    streak.addLine(to: point)
                    context.stroke(streak, with: .color(accentColor.opacity(0.36 * sample.opacity)),
                                   lineWidth: size * 0.65)
                }
                let dot = CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
                context.fill(Path(ellipseIn: dot), with: .color(accentColor.opacity(0.88 * sample.opacity)))
            }
        }
    }

    private var accentColor: Color { .white }

    /// Высота кучи в точке x: одна формула для глифов и для старта частиц.
    /// иначе частицы стартовали выше бугра (владелец 03.12.2026).
    /// «Вылетали с горки, а не над ней» — то же требование.
    private func moundHeight(_ x: CGFloat, _ w: CGFloat, _ t: Double, _ env: Double, loudness: Double) -> CGFloat {
        let amplitude = CGFloat(0.55 + 0.45 * min(1, max(0, loudness)))
        return env * GlyphComposerGeometry.moundPeakHeight * min(1, shape(x, w, t)) * amplitude
    }

    private func moundCentre(_ w: CGFloat, _ t: Double) -> CGFloat {
        w * CGFloat(0.52 + 0.035 * sin(t * 0.9) + 0.02 * sin(t * 2.3 + 1))
    }

    private func shape(_ x: CGFloat, _ w: CGFloat, _ t: Double) -> CGFloat {
        let c = moundCentre(w, t)
        let dx = abs(x - c) / (w * 0.50)
        let triangle = dx < 1 ? pow(1 - dx, 1.15) : 0
        let gauss = exp(-pow((x - c) / (w * 0.24), 2))
        let offset = w * CGFloat(0.1 * sin(t * 1.3 + 1))
        let secondary = 0.3 * exp(-pow((x - c - offset) / (w * 0.06), 2))
        let offset2 = w * CGFloat(-0.14 * sin(t * 0.7 + 2))
        let third = CGFloat(0.22 * max(0, sin(t * 1.9))) * exp(-pow((x - c - offset2) / (w * 0.05), 2))
        let beat = CGFloat(0.78 + 0.16 * (0.5 + 0.5 * sin(t * 6.2)) * (0.5 + 0.5 * sin(t * 2.9 + 1)))
        let pile = (0.6 * triangle + 0.4 * gauss + secondary + third) / 1.05
        let edgeWidth = max(10, min(30, w * 0.12))
        let edgeFade = min(1, max(0, min(x, w - x) / edgeWidth))
        return (0.18 + 0.82 * pile * beat) * edgeFade
    }

    private func bezier(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint, _ u: Double) -> CGPoint {
        // The small grains travel briskly along the curve without slowing
        // to a stationary row of dots at their destinations.
        let q = min(1, max(0, u))
        let a = 1 - q
        return CGPoint(x: a * a * start.x + 2 * a * q * control.x + q * q * end.x,
                       y: a * a * start.y + 2 * a * q * control.y + q * q * end.y)
    }


}

private func clamp01(_ value: Double) -> Double { min(1, max(0, value)) }

private func noise(_ a: Double, _ b: Double, _ c: Double = 0) -> Double {
    let s = sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
    return s - floor(s)
}
