import Foundation
import CoreGraphics

/// Тайминги переноса слов из холма в поле — из браузерного образца
/// (glyph-mound-voice-input.tsx, блок T), а не выдуманные.
///
/// Там слово вылетает из кучи и становится читаемым только после прилёта:
/// полёт 0.62 с, слово печатается ровно тогда, когда частицы долетели, а
/// следующие слова идут с шагом 0.3 с. Пока эти числа жили в разных местах,
/// текст и частицы шли вразнобой.
enum GlyphFlight {
    /// Полёт слова из вершины к строке.
    static let duration: TimeInterval = 0.62
    /// Шаг между соседними словами.
    static let wordStep: TimeInterval = 0.3

    static func moundEnvelope(age: TimeInterval, thinkingAge: TimeInterval? = nil) -> Double {
        if let thinkingAge {
            let since = max(0, thinkingAge)
            let start = moundEnvelope(age: age - since)
            let u = min(1, since / 0.8)
            let eased = u * u * (3 - 2 * u)
            return start + (0.24 - start) * eased
        }
        let u = min(1, max(0, (age - 0.05) / 0.9))
        return u * u * (3 - 2 * u)
    }

    /// Все частицы прибывают одновременно, даже если стартовали с задержкой.
    static func progress(age: TimeInterval, delay: TimeInterval = 0) -> Double {
        let start = min(max(0, delay), duration * 0.5)
        return min(1, max(0, (age - start) / (duration - start)))
    }

    static func opacity(age: TimeInterval) -> Double {
        let u = min(1, max(0, (age - duration) / 0.18))
        return u * u * (3 - 2 * u)
    }
}

/// Геометрия композера и слов: принимает ширину контейнера и измеренные
/// ширины, не обращается к экрану и не зависит от iOS.
enum GlyphWordLayout {
    static let fontSize: CGFloat = 16
    static let lineHeight: CGFloat = 22
    static let spacing: CGFloat = 4

    static func frames(widths: [CGFloat], width: CGFloat,
                       inset: CGSize = CGSize(width: 16, height: 12),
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
    static let footerHeight: CGFloat = 84
    static let controlSize: CGFloat = 44
    static let horizontalInset: CGFloat = 12
    static let moundPeakHeight: CGFloat = 58

    static func maximumTextHeight(availableHeight: CGFloat?) -> CGFloat {
        // Старые места вызова без измерения контейнера сохраняют прежний бюджет.
        guard let availableHeight else { return 192 }
        return max(minimumTextHeight, availableHeight - footerHeight - 12)
    }

    static func textHeight(for contentHeight: CGFloat, availableHeight: CGFloat? = nil) -> CGFloat {
        min(maximumTextHeight(availableHeight: availableHeight), max(minimumTextHeight, contentHeight))
    }

    static func showsSend(isFocused: Bool, hasDraft: Bool) -> Bool {
        isFocused || hasDraft
    }

    static func footerFrames(in size: CGSize) -> (stop: CGRect, mound: CGRect) {
        let bottom = max(controlSize, size.height - 12)
        let stop = CGRect(x: max(horizontalInset, size.width - horizontalInset - controlSize),
                          y: bottom - controlSize, width: controlSize, height: controlSize)
        let mound = CGRect(x: horizontalInset, y: max(0, size.height - footerHeight),
                           width: max(0, stop.minX - horizontalInset * 2),
                           height: min(footerHeight - 12, bottom))
        return (stop, mound)
    }

    static func flightTargetIsVisible(_ rect: CGRect, viewport: CGRect) -> Bool {
        !rect.isEmpty && viewport.contains(rect)
    }

    static func visibleWordFrames(_ frames: [CGRect], scrollOffset: CGFloat) -> [CGRect] {
        frames.map { $0.offsetBy(dx: 0, dy: -scrollOffset) }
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
