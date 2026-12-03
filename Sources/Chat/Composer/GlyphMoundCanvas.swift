import SwiftUI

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
///
/// Порт браузерного образца (`glyph-mound-voice-input.tsx`): форма
/// треугольника с гауссовым сглаживанием, второй и третий горбы, «слоговая»
/// пульсация громкости, глифы перекатываются 12 раз в секунду. Частицы не
/// хранятся в состоянии — каждая вычисляется из номера слова и своего сида,
/// поэтому кадр не зависит от предыдущих.
struct GlyphMoundCanvas: View {
    /// Настоящая громкость микрофона, 0…1. Добавляет амплитуду к движению.
    let level: Double
    /// Слова текущей диктовки: к ним летят частицы.
    let words: [MoundWord]
    let phase: MoundPhase
    /// Когда началась диктовка.
    let takeStart: Date?
    /// Когда сменилась фаза (для затухания на «разбираю»).
    let phaseStart: Date?

    /// Поля текстовой области — те же, что у поля ввода в панели.
    var textInset = CGSize(width: 16, height: 12)
    var textRightInset: CGFloat = 76
    var textFontSize: CGFloat = 16
    var lineHeight: CGFloat = 19.5

    private let rows = 12
    private let cellWidth: CGFloat = 5.0
    private let rowHeight: CGFloat = 7.6
    private let glyphFont: CGFloat = 7.8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 45.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let now = timeline.date
                draw(&context, size, now: now)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - время

    /// Сколько секунд идёт дубль.
    private func elapsed(_ now: Date) -> Double {
        guard let takeStart else { return 0 }
        return max(0, now.timeIntervalSince(takeStart))
    }

    /// Подъём за секунду после нажатия, затухание до 24% на «разбираю».
    private func envelope(_ now: Date) -> Double {
        let t = elapsed(now)
        switch phase {
        case .idle, .preparing:
            return 0
        case .listening:
            return smooth((t - 0.05) / 1.0)
        case .thinking:
            guard let phaseStart else { return 0.24 }
            let since = max(0, now.timeIntervalSince(phaseStart))
            return 0.24 * (1 - smooth(since / 1.6))
        }
    }

    // MARK: - рисование

    private func draw(_ context: inout GraphicsContext, _ size: CGSize, now: Date) {
        let env = envelope(now)
        guard env > 0.005, size.width > 8 else { return }
        let t = elapsed(now)
        let base = size.height - 6

        drawMound(&context, size, t: t, env: env)
        if !reduceMotion {
            drawParticles(&context, size, t: t, env: env, base: base)
        }
    }

    private func drawMound(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double) {
        let w = size.width
        let base = size.height - 6
        let columns = max(1, Int((w - 8) / cellWidth))
        let x0 = (w - CGFloat(columns) * cellWidth) / 2
        let centre = moundCentre(w, t)
        let loudness = 0.55 + 0.45 * min(1, max(0, level))
        let frameSeed = floor(t * 12)

        for column in 0..<columns {
            let x = x0 + (CGFloat(column) + 0.5) * cellWidth
            let height = env * 62 * shape(x, w, t, loudness: loudness)
            let floor = env * exp(-pow((x - centre) / (w * 0.33), 8))
            for row in 0..<rows {
                let yc = CGFloat(row) * rowHeight + rowHeight / 2
                let d = height - yc
                var lv = d > 0 ? clamp01(d / (30 * max(0.45, env)) + 0.3) : -1
                if row == 0, floor > 0.2 { lv = max(lv, 0.18 + 0.3 * floor) }

                var alpha: Double
                if lv < 0 {
                    // Редкие глифы висят над поверхностью кучи.
                    if d < -14 || abs(x - centre) > w * 0.34 { continue }
                    let seed = noise(Double(column * rows + row), frameSeed)
                    if seed > 0.1 * env { continue }
                    lv = 0.05
                    alpha = 0.32 * env
                } else {
                    let n = noise(Double(column), Double(row), frameSeed)
                    if row > 0, n < 0.1 * (1 - lv) { continue }
                    lv = clamp01(lv * (0.75 + 0.4 * n))
                    alpha = (0.22 + 0.78 * lv) * min(1, env * 3)
                }

                let glyph = pickCharacter(lv, column: column, row: row, frame: frameSeed)
                var text = context.resolve(Text(String(glyph)).font(.system(size: glyphFont, weight: .medium, design: .monospaced))) // design-system-guard: ignore — глиф это текстура, не текст
                text.shading = .color(tint(alpha: alpha, level: lv))
                context.draw(text, at: CGPoint(x: x, y: base - yc + 2), anchor: .center)
            }
        }
    }

    private func drawParticles(_ context: inout GraphicsContext, _ size: CGSize, t: Double, env: Double, base: CGFloat) {
        let w = size.width
        let centre = moundCentre(w, t)
        let areaWidth = max(40, w - textInset.width - textRightInset)

        // Куда слово легло в поле: считаем по порядку, с переносом строк.
        let now = Date()
        var cursor = CGPoint(x: textInset.width, y: textInset.height)
        var rects: [CGRect] = []

        for word in words {
            let resolved = context.resolve(Text(word.text).font(.system(size: textFontSize))) // design-system-guard: ignore — только замер геометрии, текст не рисуется
            let width = resolved.measure(in: size).width
            if cursor.x + width > textInset.width + areaWidth {
                cursor.x = textInset.width
                cursor.y += lineHeight
            }
            rects.append(CGRect(x: cursor.x, y: cursor.y, width: width, height: lineHeight))
            cursor.x += width + 4
        }

        for (index, word) in words.enumerated() {
            guard index < rects.count else { continue }
            let rect = rects[index]
            let n = min(30, 14 + word.text.count * 2)
            for k in 0..<n {
                let seed = Double(word.id * 1000 + k)
                let r1 = noise(seed, 1)
                let r2 = noise(seed, 2)
                let r3 = noise(seed, 3)
                let r4 = noise(seed, 4)
                let born = word.born.addingTimeInterval(r1 * 0.3)
                let duration = 0.42 + r2 * 0.22
                let u = max(0, now.timeIntervalSince(born) / duration)
                guard u <= 1.45 else { continue }

                let startX = centre + (r3 - 0.5) * w * 0.13
                let startY = base - env * 62 * shape(startX, w, t, loudness: 1) + 4
                let endX = rect.minX + r4 * rect.width
                let endY = rect.midY + (r1 - 0.5) * rect.height * 0.7
                let cX = (startX + endX) / 2 + (r2 - 0.3) * 50
                let cY = min(startY, endY) - 6 - r3 * 26

                let fade = u <= 1 ? 1 : 1 - (u - 1) / 0.45
                let point = bezier(CGPoint(x: startX, y: startY),
                                   CGPoint(x: cX, y: cY),
                                   CGPoint(x: endX, y: endY),
                                   min(1, u))
                let size = 1.5 + r4 * 1.1

                if u > 0.04, u < 1 {
                    let behind = bezier(CGPoint(x: startX, y: startY),
                                        CGPoint(x: cX, y: cY),
                                        CGPoint(x: endX, y: endY),
                                        max(0, u - 0.07))
                    var streak = Path()
                    streak.move(to: behind)
                    streak.addLine(to: point)
                    context.stroke(streak, with: .color(accentColor.opacity(0.4 * fade)), lineWidth: size * 0.7)
                }

                let square = CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
                context.fill(Path(square), with: .color(accentColor.opacity(0.95 * fade)))
            }
        }
    }

    // MARK: - геометрия

    private var accentColor: Color { .white }
    private var tintBase: Color { .white }

    private func tint(alpha: Double, level: Double) -> Color {
        tintBase.opacity(min(1, alpha))
    }

    private func moundCentre(_ w: CGFloat, _ t: Double) -> CGFloat {
        w * CGFloat(0.52 + 0.035 * sin(t * 0.9) + 0.02 * sin(t * 2.3 + 1))
    }

    /// Куча: почти треугольник, сглаженный гауссианой, плюс бегающие горбы.
    private func shape(_ x: CGFloat, _ w: CGFloat, _ t: Double, loudness: Double) -> CGFloat {
        let c = moundCentre(w, t)
        let dx = abs(x - c) / (w * 0.33)
        let triangle = dx < 1 ? pow(1 - dx, 1.15) : 0
        let gauss = exp(-pow((x - c) / (w * 0.15), 2))
        let offset = w * CGFloat(0.1 * sin(t * 1.3 + 1))
        let secondary = 0.3 * exp(-pow((x - c - offset) / (w * 0.06), 2))
        let offset2 = w * CGFloat(-0.14 * sin(t * 0.7 + 2))
        let third = CGFloat(0.22 * max(0, sin(t * 1.9))) * exp(-pow((x - c - offset2) / (w * 0.05), 2))
        let beat = 0.7 + 0.22 * (0.5 + 0.5 * sin(t * 8.3)) * (0.5 + 0.5 * sin(t * 2.9 + 1))
            + 0.08 * sin(t * 11.3 + Double(x) * 0.035)
        let pile = (0.6 * triangle + 0.4 * gauss + secondary + third) / 1.05
        return pile * CGFloat(beat) * CGFloat(loudness)
    }

    private func bezier(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint, _ u: Double) -> CGPoint {
        let q = u < 0.5 ? 4 * u * u * u : 1 - pow(-2 * u + 2, 3) / 2
        let a = 1 - q
        return CGPoint(x: a * a * start.x + 2 * a * q * control.x + q * q * end.x,
                       y: a * a * start.y + 2 * a * q * control.y + q * q * end.y)
    }

    private func pickCharacter(_ level: Double, column: Int, row: Int, frame: Double) -> Character {
        let faint = Array(".,:;~-=+'")
        let low = Array("()/|1?ijltfrxvnuczj")
        let mid = Array("JUYXCLQ0Zmwqpdbkhao")
        let high = Array("*#%&8$BMW@")
        let tier = level < 0.12 ? faint : level < 0.38 ? low : level < 0.62 ? mid : high
        let index = Int(noise(Double(column), Double(row), frame) * Double(tier.count)) % tier.count
        return tier[index]
    }
}

private func clamp01(_ value: Double) -> Double { min(1, max(0, value)) }

private func smooth(_ value: Double) -> Double {
    let x = clamp01(value)
    return x * x * (3 - 2 * x)
}

/// Стабильный шум [0, 1): одинаковый на одинаковых входах.
private func noise(_ a: Double, _ b: Double, _ c: Double = 0) -> Double {
    let s = sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
    return s - floor(s)
}
