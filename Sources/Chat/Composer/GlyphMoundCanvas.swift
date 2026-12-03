import SwiftUI

/// Холм из символов — вместо полосатой волны.
///
/// Высота клетки зависит от громкости, у вершины символы редкие и светлые,
/// у основания — плотные и тусклые. Слова частичного распознавания всплывают
/// над вершиной справа налево, последнее — у правого края.
///
/// Рисуется в Canvas: глифы это текстура, а не читаемый текст, поэтому кегль
/// задаёт плотность сетки (у сторожa дизайн-системы на это стоит пометка).
struct GlyphMoundCanvas: View {
    /// Мгновенная громкость микрофона, 0…1.
    let level: Double
    /// Слова частичного распознавания, уже разобранные на части.
    let words: [String]
    var height: CGFloat = 30
    var tint: Color = .secondary
    var accent: Color = .primary

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { _ in
            Canvas { context, size in
                drawMound(&context, size)
                drawWords(&context, size)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private var moundTop: CGFloat {
        let level = min(1, max(0, self.level))
        return max(3, height * (0.1 + 0.9 * level))
    }

    private func drawMound(_ context: inout GraphicsContext, _ size: CGSize) {
        guard size.width > 8, size.height > 6 else { return }
        let top = moundTop
        let base = size.height - 1
        let pitch: CGFloat = 4.6
        let rowHeight: CGFloat = 5.4
        let columns = max(1, Int(size.width / pitch))
        let rows = max(1, Int(top / rowHeight) + 1)
        let centre = size.width * 0.5

        for column in 0..<columns {
            let x = (CGFloat(column) + 0.5) * pitch
            let distance = abs(x - centre) / max(1, size.width * 0.46)
            let profile = distance < 1 ? pow(1 - distance, 1.3) : 0
            let columnTop = top * profile
            for row in 0..<rows {
                let y = CGFloat(row) * rowHeight
                guard y < columnTop else { continue }
                let depth = 1 - y / max(1, columnTop)
                // У самой вершины глифы разрежены: там тонкая линия, а не стена.
                guard depth > 0.22 || glyphNoise(column, row) > 0.5 else { continue }
                let glyph = glyphCharacter(depth: depth, column: column, row: row)
                var text = context.resolve(Text(String(glyph)).font(.system(size: 6.4, weight: .medium, design: .monospaced))) // design-system-guard: ignore — глиф это текстура, не текст
                text.shading = .color(depth > 0.82 ? accent.opacity(0.8) : tint.opacity(0.22 + 0.62 * depth))
                context.draw(text, at: CGPoint(x: x, y: base - y), anchor: .center)
            }
        }
    }

    private func drawWords(_ context: inout GraphicsContext, _ size: CGSize) {
        guard !words.isEmpty else { return }
        var cursor = size.width
        for word in words.suffix(3).reversed() {
            var resolved = context.resolve(Text(word).font(TFFont.caption))
            let width = resolved.measure(in: size).width
            let x = cursor - width
            guard x > 4 else { return }
            resolved.shading = .color(accent.opacity(0.6))
            context.draw(resolved, at: CGPoint(x: x, y: 0), anchor: .topLeading)
            cursor = x - 8
        }
    }

    private func glyphCharacter(depth: CGFloat, column: Int, row: Int) -> Character {
        let tiers: [[Character]] = [
            [".", ",", ":", ";", "~", "-", "=", "+", "'"],
            ["(", ")", "/", "|", "1", "?", "i", "j", "l", "t", "f", "r"],
            ["J", "U", "Y", "X", "C", "L", "Q", "0", "Z", "m", "w", "q"],
            ["*", "#", "%", "&", "8", "$", "B", "M", "W", "@"],
        ]
        let tier = tiers[min(tiers.count - 1, Int(depth * CGFloat(tiers.count)))]
        let index = Int(glyphNoise(column, row) * Double(tier.count)) % tier.count
        return tier[index]
    }
}

/// Шум без состояния: нужен, чтобы решётка не выглядела одинаковой на каждом
/// кадре, но и не мигала.
private func glyphNoise(_ a: Int, _ b: Int) -> Double {
    let value = sin(Double(a) * 12.9898 + Double(b) * 78.233) * 43758.5453
    return value - floor(value)
}
