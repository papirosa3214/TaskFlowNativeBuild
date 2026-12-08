import Foundation
import Observation

@main
struct CardToneStand {
    static func main() {
        let initial = TFCardTone(base: TFCardTone.standard)
        precondition(initial.hex(.card) == "#242424")
        precondition(initial.hex(.nested) == "#2B2B2B")
        precondition(initial.hex(.deep) == "#101010")
        precondition(TFCardTone(base: Int.min).base == TFCardTone.range.lowerBound)
        precondition(TFCardTone(base: Int.max).base == TFCardTone.range.upperBound)

        func luminance(_ channel: Int) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        for base in TFCardTone.range {
            let tone = TFCardTone(base: base)
            precondition(tone.channel(.nested) - tone.channel(.card) == 7)
            precondition(tone.channel(.card) - tone.channel(.deep) == 20)
            precondition((luminance(148) + 0.05) / (luminance(tone.channel(.nested)) + 0.05) >= 4.5)
        }

        let name = "TaskFlow.CardToneStand.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { fatalError("Missing defaults suite") }
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = TFCardTonePreferences(defaults: defaults)
        precondition(preferences.tone == initial)

        final class Change: @unchecked Sendable { var fired = false }
        let change = Change()
        withObservationTracking {
            _ = preferences.tone.hex(.card)
        } onChange: {
            change.fired = true
        }
        preferences.select(TFCardTone.range.lowerBound)
        precondition(change.fired)
        precondition(TFCardTonePreferences(defaults: defaults).tone.base == TFCardTone.range.lowerBound)
        preferences.select(TFCardTone.standard)
        precondition(TFCardTonePreferences(defaults: defaults).tone == initial)
        print("Card tone: default, bounds, contrast, observation, persistence and reset passed")
    }
}
