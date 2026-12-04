import Foundation

/// Владелец 04.12.2026: промежуточные слова выходили кривыми и потом сами
/// исправлялись. Повторный разбор показал потерю окон при низкой уверенности.
/// Уже выданные ASR-окнами части токенов. Библиотека убрала перекрытие
/// окон и нормализовала границы слов; здесь только сборка текста показа.
/// Подтверждение по confidence не управляет накоплением всей фразы.
public struct DictationPreviewText: Equatable {
    private var pieces = ""

    public init() {}

    public mutating func append(tokens: [String]) {
        pieces += tokens.joined()
    }

    public var display: String {
        pieces.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isEmpty: Bool { display.isEmpty }
}

/// Разбор частичного текста на слова с устойчивой идентичностью.
///
/// ASR отдаёт фразу окнами, поэтому вид не может просто перерисовать список:
/// уже показанные слова обязаны остаться на месте, иначе каждые 0.5 с анимация
/// начиналась бы сначала. Здесь считается, сколько слов совпало с прошлым
/// показом — всё, что после этого, новое.
public enum DictationWordReveal {
    /// Слова частичного текста. Режем по пробельным, как это делает движок.
    public static func words(in text: String) -> [String] {
        text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" })
            .map(String.init)
    }

    /// Свести прошлый проход с текущим: общий префикс сохраняет позиции.
    /// `firstNew` — индекс первого слова, которое надо анимировать.
    public static func merged(previous: [String], current: [String]) -> (words: [String], firstNew: Int) {
        var shared = 0
        while shared < previous.count, shared < current.count, previous[shared] == current[shared] {
            shared += 1
        }
        return (current, shared)
    }
}
