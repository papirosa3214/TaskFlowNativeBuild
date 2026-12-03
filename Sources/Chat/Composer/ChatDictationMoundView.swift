import SwiftUI

/// Холм из символов вместо полосок — вид диктовки в композере чата.
///
/// Громкость поднимает холм (он «дышит» речью), а частичный текст ASR
/// проявляется над вершиной словами: каждое новое слово поднимается из
/// вершины и остаётся в строке, пока его не сменит следующее распознавание.
/// Полосатую волну (`VoiceRecordingWaveformView`) это не заменяет: та
/// осталась для записи голосовых сообщений.
struct ChatDictationMoundView: View {
    /// Мгновенная громкость микрофона, 0…1.
    let level: Double
    /// Частичный текст от `DictationEngine.partialText`.
    let text: String
    /// Цвет глифов холма.
    let color: Color
    /// Цвет частиц и пиковых клеток.
    let peakColor: Color
    var maxHeight: CGFloat = 34

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Слова, уже показанные на экране, с моментом появления. Идентичность
    /// важна: если ASR переписал начало фразы, старые слова не должны
    /// перезапускать анимацию.
    @State private var revealed: [RevealedWord] = []

    struct RevealedWord: Identifiable {
        let id: Int
        let text: String
        let born: Date
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let now = timeline.date
            Canvas { context, size in
                draw(into: &context, size: size, now: now)
            }
        }
        .frame(height: maxHeight)
        .onChange(of: text) { _, newValue in
            reveal(newValue)
        }
        .accessibilityHidden(true)
    }

    // MARK: - слова

    private func reveal(_ incoming: String) {
        let current = DictationWordReveal.words(in: incoming)
        guard !current.isEmpty else { return }
        let (merged, firstNew) = DictationWordReveal.merged(
            previous: revealed.map(\.text),
            current: current
        )
        guard merged != revealed.map(\.text) else { return }

        var next: [RevealedWord] = []
        next.reserveCapacity(merged.count)
        let now = Date()
        for (index, word) in merged.enumerated() {
            if index < firstNew, index < revealed.count, revealed[index].text == word {
                next.append(revealed[index])
            } else {
                // Новое (или переписанное) слово получает свой момент рождения:
                // оно поднимается из вершины, остальные стоят на месте.
                next.append(RevealedWord(id: index, text: word, born: now))
            }
        }
        revealed = Array(next.suffix(6))
    }

    // MARK: - рисование

    private func draw(into context: inout GraphicsContext, size: CGSize, now: Date) {
        guard size.width > 4, size.height > 4 else { return }
        let base = size.height - 2
        let amplitude = maxHeight
        let level = min(1, max(0, self.level))
        // Дыхание поверх громкости: тихая речь не должна превращаться в
        // плоскую линию, а крик — в стену.
        let breath = 0.12 + 0.88 * level
        let moundHeight = max(3, amplitude * breath)
        let centre = size.width * 0.5

        drawMound(into: &context, size: size, base: base, height: moundHeight, centre: centre)
        drawWords(into: &context, size: size, base: base, moundHeight: moundHeight, centre: centre, now: now)
    }

    /// Решётка глифов: чем ближе клетка к вершине, тем плотнее и ярче символ.
    private func drawMound(into context: inout GraphicsContext, size: CGSize, base: CGFloat, height: CGFloat, centre: CGFloat) {
        let pitch: CGFloat = 4.6
        let rowHeight: CGFloat = 5.6
        let columns = max(1, Int(size.width / pitch))
        let rows = max(1, Int(min(height, maxHeight) / rowHeight) + 1)
        let x0 = (size.width - CGFloat(columns) * pitch) / 2
        let seed = Int(Date().timeIntervalSince1970 * 2)

        for column in 0..<columns {
            let x = x0 + (CGFloat(column) + 0.5) * pitch
            let distance = abs(x - centre) / max(1, size.width * 0.42)
            let profile = distance < 1 ? pow(1 - distance, 1.2) : 0
            let columnTop = height * profile
            for row in 0..<rows {
                let y = CGFloat(row) * rowHeight
                guard y < columnTop else { continue }
                let depth = 1 - y / max(1, columnTop)
                // Разрежение: у самой вершины глифы редкие, у основания плотные.
                let noise = glyphMoundNoise(Double(column), Double(row), Double(seed % 97))
                guard depth > 0.22 || noise > 0.55 else { continue }
                let alpha = 0.25 + 0.75 * depth
                let glyph = glyphFor(level: depth)
                // глифы — текстура холма, а не читаемый текст: кегль задаёт плотность сетки
                var text = context.resolve(Text(String(glyph)).font(.system(size: 6.4, weight: .medium, design: .monospaced))) // design-system-guard: ignore
                text.shading = .color(depth > 0.8 ? peakColor.opacity(alpha) : color.opacity(alpha))
                context.draw(text, at: CGPoint(x: x, y: base - y - 1), anchor: .center)
            }
        }
    }

    /// Частичные слова: поднимаются из вершины и встают в строку над холмом.
    private func drawWords(
        into context: inout GraphicsContext,
        size: CGSize,
        base: CGFloat,
        moundHeight: CGFloat,
        centre: CGFloat,
        now: Date
    ) {
        guard !revealed.isEmpty else { return }
        let visible = revealed.suffix(3)
        let peakY = base - moundHeight
        var cursor = centre + 4
        for word in visible.reversed() {
            let age = now.timeIntervalSince(word.born)
            let appear = reduceMotion ? 1 : min(1, age / 0.45)
            let eased = appear * appear * (3 - 2 * appear)
            let y = reduceMotion ? peakY - 8 : peakY - 2 - 8 * eased
            let resolved = context.resolve(
                Text(word.text)
                    .font(TFFont.caption)
            )
            let width = resolved.measure(in: size).width
            let x = max(10, cursor - width)
            var copy = resolved
            copy.shading = .color(peakColor.opacity(0.35 + 0.55 * eased))
            context.draw(copy, at: CGPoint(x: x, y: y), anchor: .center)
            cursor = x - 6
            if x < size.width * 0.18 { break }
        }
    }

    private func glyphFor(level: CGFloat) -> Character {
        let tier: [Character] = level > 0.8
            ? ["*", "#", "%", "&", "8", "$", "B", "M", "W", "@"]
            : level > 0.5
                ? ["J", "U", "Y", "X", "C", "L", "Q", "0", "Z", "m", "w", "q", "p", "d", "b", "k", "h", "a", "o"]
                : level > 0.25
                    ? ["(", ")", "/", "|", "1", "?", "i", "j", "l", "t", "f", "r", "x", "v", "n", "u", "c", "z"]
                    : [".", ",", ":", ";", "~", "-", "=", "+", "'"]
        let index = Int(abs(glyphMoundNoise(Double(tier.count), Double(level * 100), 7)) * Double(tier.count)) % tier.count
        return tier[index]
    }
}

/// Шум без состояния: тот же приём, что в старом холме-прототипе — дешёвый и
/// стабильный в пределах одного прохода.
private func glyphMoundNoise(_ a: Double, _ b: Double, _ c: Double) -> Double {
    let value = sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
    return value - floor(value)
}
