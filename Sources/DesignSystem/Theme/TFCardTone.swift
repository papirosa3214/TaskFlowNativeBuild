import Foundation
import Observation

/// Единая шкала тёмных карточек. Смещения сохраняют исходные три оттенка.
struct TFCardTone: Equatable {
    enum Surface {
        case deep, card, nested
    }

    static let standard = 36
    // При 38 вложенная подложка #2D2D2D: контраст с tfDim не ниже 4,5:1.
    static let range = 28 ... 38

    let base: Int

    init(base: Int) {
        self.base = min(max(base, Self.range.lowerBound), Self.range.upperBound)
    }

    func channel(_ surface: Surface) -> Int {
        switch surface {
        case .deep: base - 20
        case .card: base
        case .nested: base + 7
        }
    }

    func hex(_ surface: Surface) -> String {
        let gray = channel(surface)
        return String(format: "#%02X%02X%02X", gray, gray, gray)
    }
}

/// Читается при построении SwiftUI-цвета. UIKit получает уже готовые значения,
/// а SwiftUI наблюдает за тоном, не пересоздавая дерево навигации.
@Observable
final class TFCardTonePreferences {
    static let shared = TFCardTonePreferences(defaults: .standard)
    private static let key = "taskflow_dark_card_tone"
    private let defaults: UserDefaults

    private(set) var tone: TFCardTone

    init(defaults: UserDefaults) {
        self.defaults = defaults
        tone = TFCardTone(base: defaults.object(forKey: Self.key) as? Int ?? TFCardTone.standard)
    }

    func select(_ base: Int) {
        let updated = TFCardTone(base: base)
        guard updated != tone else { return }
        tone = updated
        if updated.base == TFCardTone.standard {
            defaults.removeObject(forKey: Self.key)
        } else {
            defaults.set(updated.base, forKey: Self.key)
        }
    }
}
