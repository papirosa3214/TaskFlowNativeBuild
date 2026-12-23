import Foundation
import CoreGraphics

/// Временная шкала текста из исходного браузерного образца. Визуальный
/// поток частиц теперь имеет отдельные, более короткие полёты, но момент
/// появления слова и длительность проявления букв не меняются.
enum GlyphFlight {
    /// Возраст слова, при котором начинается проявление текста.
    static let duration: TimeInterval = 0.62
    /// Шаг между соседними словами. Владелец 06.12.2026: задержка после речи
    /// высоковата — шаг укорочен, полёт и синхронизация искр не менялись.
    static let wordStep: TimeInterval = 0.22
    static let fadeDuration: TimeInterval = 0.18

    static func revealTiming(age: TimeInterval) -> (delay: TimeInterval, fade: TimeInterval) {
        (max(0, duration - age), min(fadeDuration, max(0, duration + fadeDuration - age)))
    }

    struct LetterAppearance {
        let opacity: Double
        let blur: Double
    }

    /// The word already occupies its final layout. The first impacts make
    /// a diffuse, visible letter; it resolves in the same bounded window.
    static func letterAppearance(elapsed: TimeInterval, index: Int, count: Int) -> LetterAppearance {
        let lead = letterStartOffset(index: max(0, count - 1), count: count)
        let offset = letterStartOffset(index: index, count: count)
        let u = min(1, max(0, (elapsed - offset) / (fadeDuration - lead)))
        let smooth = u * u * (3 - 2 * u)
        let quick = min(1, u / 0.18)
        let onset = quick * quick * (3 - 2 * quick)
        return LetterAppearance(opacity: 0.32 * onset + 0.68 * smooth,
                                blur: 3.8 * (1 - smooth))
    }

    static func letterOpacity(elapsed: TimeInterval, index: Int, count: Int) -> Double {
        letterAppearance(elapsed: elapsed, index: index, count: count).opacity
    }

    static func letterStartOffset(index: Int, count: Int) -> TimeInterval {
        guard count > 1 else { return 0 }
        let last = count - 1
        let lead = min(0.10, Double(last) * 0.014)
        return lead * Double(min(last, max(0, index))) / Double(last)
    }

    static func landedCount<Word>(in words: [Word], from previous: Int, at now: Date,
                                  born: (Word) -> Date) -> Int {
        var index = min(words.count, max(0, previous))
        while index < words.count, now.timeIntervalSince(born(words[index])) >= duration {
            index += 1
        }
        return index
    }

    static func moundEnvelope(age: TimeInterval, thinkingAge: TimeInterval? = nil) -> Double {
        if let thinkingAge {
            let since = max(0, thinkingAge)
            return moundEnvelope(age: age - since)
        }
        let u = min(1, max(0, (age - 0.05) / 0.9))
        return u * u * (3 - 2 * u)
    }
}

/// Independent grain clock. The letter's existing reveal is the target of
/// a short volley, not a simultaneous landing of particles on a baseline.
struct GlyphParticleFlight {
    struct Sample {
        let progress: Double
        let opacity: Double
    }

    let letter: Int
    let targetFraction: Double
    let launch: TimeInterval
    let arrival: TimeInterval

    static func count(for glyphCount: Int) -> Int {
        guard glyphCount > 0 else { return 0 }
        return max(24, min(9, glyphCount) * 8)
    }

    init(index: Int, count: Int, glyphCount: Int, jitter: Double, speed: Double) {
        let fraction = (Double(index) + 0.5) / Double(max(1, count))
        let position = fraction * Double(max(1, glyphCount))
        letter = max(0, min(glyphCount - 1, Int(position)))
        targetFraction = fraction
        let withinLetter = position - floor(position)
        let offset = GlyphFlight.letterStartOffset(index: letter, count: glyphCount)
        // A tight volley hits this letter immediately before and during
        // its diffuse reveal, instead of disappearing a third of a second
        // before any text is visible.
        let impact = GlyphFlight.duration + offset - 0.035 + 0.095 * withinLetter
            + (min(1, max(0, jitter)) - 0.5) * 0.016
        arrival = min(GlyphFlight.duration + GlyphFlight.fadeDuration - 0.007, impact)
        let travel = 0.16 + 0.10 * min(1, max(0, speed))
        launch = max(0, arrival - travel)
    }

    func sample(at age: TimeInterval) -> Sample? {
        guard age > launch, age < arrival, arrival > launch else { return nil }
        let u = (age - launch) / (arrival - launch)
        let a = min(1, u / 0.10, (1 - u) / 0.18)
        return Sample(progress: u, opacity: a * a * (3 - 2 * a))
    }
}

/// Геометрия композера и слов: принимает ширину контейнера и измеренные
/// ширины, не обращается к экрану и не зависит от iOS.
enum GlyphWordLayout {
    static let fontSize: CGFloat = 16
    static let lineHeight: CGFloat = 22
    static let spacing: CGFloat = 4

    static func frames(widths: [CGFloat], width: CGFloat,
                       inset: CGSize = CGSize(width: 16, height: 8),
                       rightInset: CGFloat = 16) -> [CGRect] {
        let available = max(1, width - inset.width - rightInset)
        var cursor = CGPoint(x: inset.width, y: inset.height)
        return widths.map { measured in
            let w = min(available, max(0, measured))
            if cursor.x > inset.width, cursor.x + w > inset.width + available {
                cursor.x = inset.width
                cursor.y += lineHeight
            }
            let rect = CGRect(x: cursor.x, y: cursor.y, width: w, height: lineHeight)
            cursor.x += w + spacing
            return rect
        }
    }
}

/// Нижний ряд закреплён у низа панели; рост текста двигает только верх.
enum GlyphComposerGeometry {
    static let minimumTextHeight: CGFloat = 44
    // Владелец 04.12.2026: ряд кнопок компактнее — воздух вокруг микрофона,
    // отправить и плюса уменьшен, текст получает больше места.
    static let footerBottomInset: CGFloat = 8
    static let footerHeight: CGFloat = 64
    static let controlSize: CGFloat = 44
    static let horizontalInset: CGFloat = 12
    private static let moundSideInset: CGFloat = 4
    static let moundPeakHeight: CGFloat = 58

    static func maximumTextHeight(availableHeight: CGFloat?) -> CGFloat {
        // Старые места вызова без измерения контейнера сохраняют прежний бюджет.
        guard let availableHeight else { return 192 }
        return max(minimumTextHeight, availableHeight - footerHeight)
    }

    static func textHeight(for contentHeight: CGFloat, availableHeight: CGFloat? = nil) -> CGFloat {
        min(maximumTextHeight(availableHeight: availableHeight), max(minimumTextHeight, contentHeight))
    }

    static func showsSend(isFocused: Bool, hasDraft: Bool) -> Bool {
        isFocused || hasDraft
    }

    static func footerFrames(in size: CGSize) -> (stop: CGRect, mound: CGRect) {
        let bottom = max(controlSize, size.height - footerBottomInset)
        let stop = CGRect(x: max(horizontalInset, size.width - horizontalInset - controlSize),
                          y: bottom - controlSize, width: controlSize, height: controlSize)
        // Текстура живёт у низа всей панели, а не в промежутке до кнопки.
        let mound = CGRect(x: moundSideInset, y: max(0, size.height - footerHeight),
                           width: max(0, size.width - 2 * moundSideInset),
                           height: min(footerHeight, size.height))
        return (stop, mound)
    }

    static func flightTargetIsVisible(_ rect: CGRect, viewport: CGRect) -> Bool {
        !rect.isEmpty && viewport.contains(rect)
    }

    static func visibleWordFrame(_ frame: CGRect, scrollOffset: CGFloat) -> CGRect {
        frame.offsetBy(dx: 0, dy: -scrollOffset)
    }
}

/// Исходная текстура: геометрия и выбор символов готовятся только по ширине.
enum GlyphMoundStyle {
    static let rows = 16
    static let cellWidth: CGFloat = 6
    static let rowHeight: CGFloat = 7
    static let fontSize: CGFloat = 8.4
    static let tiers = [Array(".,:;~-=+'"), Array("()/|1?ijltfrxvnuczj"),
                        Array("JUYXCLQ0Zmwqpdbkhao"), Array("*#%&8$BMW@")]
    static let characters = Array(Set(tiers.flatMap { $0 })).sorted()
    static let symbolIndices = Dictionary(uniqueKeysWithValues: characters.enumerated().map { ($0.element, $0.offset) })
}

struct GlyphMoundCell {
    let y: CGFloat
    let sinPhase: Double
    let cosPhase: Double
    let showsHalo: Bool
    let glyphs: [Int]

    func glyphIndex(level: Double) -> Int {
        glyphs[level < 0.12 ? 0 : level < 0.38 ? 1 : level < 0.62 ? 2 : 3]
    }
}

struct GlyphMoundColumn {
    let x: CGFloat
    let cells: [GlyphMoundCell]
}

struct GlyphMoundGrid {
    let columns: [GlyphMoundColumn]

    init(width: CGFloat) {
        guard width > 8, width.isFinite else { columns = []; return }
        let count = max(1, Int((width - 8) / GlyphMoundStyle.cellWidth))
        let x0 = (width - CGFloat(count) * GlyphMoundStyle.cellWidth) / 2
        columns = (0..<count).map { column in
            GlyphMoundColumn(x: x0 + (CGFloat(column) + 0.5) * GlyphMoundStyle.cellWidth,
                cells: (0..<GlyphMoundStyle.rows).map { row in
                    let phase = Double(column) * 0.21 + Double(row) * 0.37
                    let glyphs = GlyphMoundStyle.tiers.map { tier in
                        let index = Int(Self.noise(Double(column), Double(row), Double(tier.count)) * Double(tier.count)) % tier.count
                        return GlyphMoundStyle.symbolIndices[tier[index]]!
                    }
                    return GlyphMoundCell(y: CGFloat(row) * GlyphMoundStyle.rowHeight + GlyphMoundStyle.rowHeight / 2,
                        sinPhase: sin(phase), cosPhase: cos(phase),
                        showsHalo: Self.noise(Double(column), Double(row)) <= 0.06, glyphs: glyphs)
                })
        }
    }

    private static func noise(_ a: Double, _ b: Double, _ c: Double = 0) -> Double {
        let value = sin(a * 12.9898 + b * 78.233 + c * 37.719) * 43758.5453
        return value - floor(value)
    }
}

struct GlyphScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var contentHeight: CGFloat = 0
    var containerHeight: CGFloat = 0
    var distanceToBottom: CGFloat { max(0, contentHeight - containerHeight - offset) }
    func needsBottomAlignment(comparedTo previous: Self) -> Bool {
        contentHeight != previous.contentHeight || containerHeight != previous.containerHeight
    }

}

/// Геометрия от новых слов не должна отменять ручную прокрутку.
struct GlyphScrollFollowState {
    private(set) var followsBottom = true
    private(set) var isInteracting = false
    var shouldFollow: Bool { followsBottom && !isInteracting }

    mutating func beginInteraction() { isInteracting = true }

    mutating func updateDistanceToBottom(_ distance: CGFloat) {
        if isInteracting { followsBottom = distance <= 24 }
    }

    mutating func endInteraction(distanceToBottom: CGFloat) {
        guard isInteracting else { return }
        followsBottom = distanceToBottom <= 24
        isInteracting = false
    }
}
