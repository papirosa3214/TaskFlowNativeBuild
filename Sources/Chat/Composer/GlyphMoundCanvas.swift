import SwiftUI
import UIKit

/// Общая раскладка слов поля.
///
/// Одна и та же функция считает и где рисовать слово, и куда к нему лететь
/// частицам. Раньше раскладка была в двух местах (SwiftUI `Text` и мой расчёт),
/// поэтому частицы прилетали не к словам.
enum GlyphWordLayout {
    static let fontSize: CGFloat = 16
    static let lineHeight: CGFloat = 19.5
    static let spacing: CGFloat = 4

    static func frames(for words: [String], width: CGFloat,
                       inset: CGSize = CGSize(width: 16, height: 12),
                       rightInset: CGFloat = 76) -> [CGRect] {
        let font = UIFont.systemFont(ofSize: fontSize)
        let limit = max(40, width - inset.width - rightInset)
        var cursor = CGPoint(x: inset.width, y: inset.height)
        var out: [CGRect] = []
        out.reserveCapacity(words.count)
        for word in words {
            let w = (word as NSString).size(withAttributes: [.font: font]).width
            if cursor.x + w > inset.width + limit {
                cursor.x = inset.width
                cursor.y += lineHeight
            }
            out.append(CGRect(x: cursor.x, y: cursor.y, width: w, height: lineHeight))
            cursor.x += w + spacing
        }
        return out
    }

    static func height(for words: [String], width: CGFloat,
                       inset: CGSize = CGSize(width: 16, height: 12),
                       rightInset: CGFloat = 76) -> CGFloat {
        frames(for: words, width: width, inset: inset, rightInset: rightInset)
            .last.map { $0.maxY } ?? inset.height
    }
}

/// Слова поля, поставленные по общей раскладке — те же координаты, что у частиц.
struct GlyphWordsView: View {
    let text: String
    let width: CGFloat

    private var words: [String] {
        text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    }

    var body: some View {
        let frames = GlyphWordLayout.frames(for: words, width: width)
        ZStack(alignment: .topLeading) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                Text(word)
                    .tfTypeFont(size: GlyphWordLayout.fontSize, weight: .regular)
                    .foregroundStyle(Color.tfText)
                    .fixedSize()
                    .position(x: frames[index].midX, y: frames[index].midY)
            }
        }
        .frame(width: width, height: max(GlyphWordLayout.lineHeight,
                                         frames.last.map { $0.maxY } ?? GlyphWordLayout.lineHeight),
               alignment: .topLeading)
    }
}

/// Фаза распознавания: холм поднимается на «слушаю», замирает на «разбираю».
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
}

/// Холм-куча символов, из которой в строку ввода сыпятся частицы.
struct GlyphMoundCanvas: View {
    let level: Double
    let words: [MoundWord]
    let phase: MoundPhase
    /// Весь текст поля: по нему считается, куда именно легло каждое слово.
    let fullText: String
    let takeStart: Date?
    let phaseStart: Date?

    private let rows = 10
    private let cellWidth: CGFloat = 6.0
    private let rowHeight: CGFloat = 7.0
    private let glyphFont: CGFloat = 8.4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let now = timeline.date
                draw(&context, size, now: now)
            }
        }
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
            return smooth((t - 0.05) / 0.9)
        case .thinking:
            guard let phaseStart else { return 0.24 }
            let since = max(0, now.timeIntervalSince(phaseStart))
            return 0.24 * (1 - smooth(since / 1.6))
        }
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, now: Date) {
        let env = envelope(now)
        guard env > 0.005, size.width > 8 else { return }
        let t = elapsed(now)
        let base = size.height - 6
        drawMound(&context, size, t: t, env: env, base: base)
        if !reduceMotion {
            drawParticles(&context, size, t: t, env: env, base: base, now: now)
        }
    }

    private func drawMound(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double, base: CGFloat) {
        let w = size.width
        let columns = max(1, Int((w - 8) / cellWidth))
        let x0 = (w - CGFloat(columns) * cellWidth) / 2
        let centre = moundCentre(w, t)

        for column in 0..<columns {
            let x = x0 + (CGFloat(column) + 0.5) * cellWidth
            let height = moundHeight(x, w, t, env)
            let floor = env * exp(-pow((x - centre) / (w * 0.33), 8))
            for row in 0..<rows {
                let yc = CGFloat(row) * rowHeight + rowHeight / 2
                let d = height - yc
                var lv = d > 0 ? clamp01(d / (28 * max(0.45, env)) + 0.3) : -1
                if row == 0, floor > 0.2 { lv = max(lv, 0.18 + 0.3 * floor) }
                guard lv >= 0 || (d > -12 && abs(x - centre) < w * 0.34) else { continue }
                if lv < 0 {
                    if noise(Double(column), Double(row)) > 0.06 { continue }
                    lv = 0.08
                }
                let breathe = 0.5 + 0.5 * sin(t * 1.6 + Double(column) * 0.21 + Double(row) * 0.37)
                let alpha = (0.20 + 0.72 * lv) * (0.82 + 0.18 * breathe) * min(1, env * 3)
                let glyph = glyphCharacter(level: lv, column: column, row: row)
                var text = context.resolve(Text(String(glyph)).font(.system(size: glyphFont, weight: .medium, design: .monospaced))) // design-system-guard: ignore — глиф это текстура, не текст
                text.shading = .color(accentColor.opacity(alpha))
                context.draw(text, at: CGPoint(x: x, y: base - yc + 2), anchor: .center)
            }
        }
    }

    private func drawParticles(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double, base: CGFloat, now: Date) {
        let w = size.width
        let centre = moundCentre(w, t)

        // Раскладка — та же функция, что рисует слова в поле.
        var sequence = fullText.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        sequence.append(contentsOf: words.map(\.text))
        let rects = GlyphWordLayout.frames(for: sequence, width: w)
        let offset = max(0, rects.count - words.count)

        for (index, word) in words.enumerated() {
            let slot = offset + index
            guard slot < rects.count else { continue }
            let age = now.timeIntervalSince(word.born)
            guard age < 1.35 else { continue }
            let rect = rects[slot]
            let count = min(18, 8 + word.text.count)
            for k in 0..<count {
                let seed = Double(word.id * 137 + k)
                let r1 = noise(seed, 1), r2 = noise(seed, 2), r3 = noise(seed, 3), r4 = noise(seed, 4)
                let duration = GlyphFlight.duration + (r2 - 0.5) * 0.08
                let u = (age - r1 * 0.22) / duration
                guard u > 0, u <= 1.35 else { continue }

                let startX = centre + (r3 - 0.5) * w * 0.13
                // Старт — внутри кучи: на один ряд ниже её поверхности, чтобы
                // частицы вылетали ИЗ горки, а не висели над ней.
                let startY = base - moundHeight(startX, w, t, env) + rowHeight
                let endX = rect.minX + r4 * max(2, rect.width)
                let endY = rect.midY
                let cX = (startX + endX) / 2 + (r2 - 0.3) * 40
                let cY = min(startY, endY) - 8 - r3 * 22

                let fade = u <= 1 ? 1 : 1 - (u - 1) / 0.35
                let point = bezier(CGPoint(x: startX, y: startY),
                                   CGPoint(x: cX, y: cY),
                                   CGPoint(x: endX, y: endY),
                                   min(1, u))
                let size = CGFloat(1.4 + r4 * 1.0)

                if u > 0.06, u < 1 {
                    let behind = bezier(CGPoint(x: startX, y: startY),
                                        CGPoint(x: cX, y: cY),
                                        CGPoint(x: endX, y: endY),
                                        max(0, u - 0.06))
                    var streak = Path()
                    streak.move(to: behind)
                    streak.addLine(to: point)
                    context.stroke(streak, with: .color(accentColor.opacity(0.36 * fade)), lineWidth: size * 0.65)
                }

                let square = CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
                context.fill(Path(square), with: .color(accentColor.opacity(0.9 * fade)))
            }
        }
    }

    private var accentColor: Color { .white }

    /// Высота кучи в точке x: одна формула для глифов и для старта частиц.
    /// иначе частицы стартовали выше бугра (владелец 03.12.2026).
    /// «Вылетали с горки, а не над ней» — то же требование.
    private func moundHeight(_ x: CGFloat, _ w: CGFloat, _ t: Double, _ env: Double) -> CGFloat {
        let loudness = CGFloat(0.55 + 0.45 * min(1, max(0, level)))
        return env * 58 * shape(x, w, t) * loudness
    }

    private func moundCentre(_ w: CGFloat, _ t: Double) -> CGFloat {
        w * CGFloat(0.52 + 0.035 * sin(t * 0.9) + 0.02 * sin(t * 2.3 + 1))
    }

    private func shape(_ x: CGFloat, _ w: CGFloat, _ t: Double) -> CGFloat {
        let c = moundCentre(w, t)
        let dx = abs(x - c) / (w * 0.33)
        let triangle = dx < 1 ? pow(1 - dx, 1.15) : 0
        let gauss = exp(-pow((x - c) / (w * 0.15), 2))
        let offset = w * CGFloat(0.1 * sin(t * 1.3 + 1))
        let secondary = 0.3 * exp(-pow((x - c - offset) / (w * 0.06), 2))
        let offset2 = w * CGFloat(-0.14 * sin(t * 0.7 + 2))
        let third = CGFloat(0.22 * max(0, sin(t * 1.9))) * exp(-pow((x - c - offset2) / (w * 0.05), 2))
        let beat = CGFloat(0.78 + 0.16 * (0.5 + 0.5 * sin(t * 6.2)) * (0.5 + 0.5 * sin(t * 2.9 + 1)))
        let pile = (0.6 * triangle + 0.4 * gauss + secondary + third) / 1.05
        return pile * beat
    }

    private func bezier(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint, _ u: Double) -> CGPoint {
        let q = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
        let a = 1 - q
        return CGPoint(x: a * a * start.x + 2 * a * q * control.x + q * q * end.x,
                       y: a * a * start.y + 2 * a * q * control.y + q * q * end.y)
    }

    private func glyphCharacter(level: Double, column: Int, row: Int) -> Character {
        let faint = Array(".,:;~-=+'")
        let low = Array("()/|1?ijltfrxvnuczj")
        let mid = Array("JUYXCLQ0Zmwqpdbkhao")
        let high = Array("*#%&8$BMW@")
        let tier = level < 0.12 ? faint : level < 0.38 ? low : level < 0.62 ? mid : high
        let index = Int(noise(Double(column), Double(row), Double(tier.count)) * Double(tier.count)) % tier.count
        return tier[index]
    }
}

private func clamp01(_ value: Double) -> Double { min(1, max(0, value)) }

private func smooth(_ value: Double) -> Double {
    let x = clamp01(value)
    return x * x * (3 - 2 * x)
}

private func noise(_ a: Double, _ b: Double, _ c: Double = 0) -> Double {
    let s = sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
    return s - floor(s)
}
