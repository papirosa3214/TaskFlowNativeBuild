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

/// Streaming GigaAM and Nemotron publish a cumulative character prefix,
/// including committed subword pieces and punctuation. Never require the next
/// space to publish a word or overwrite an already accepted prefix.
struct StableDictationText {
    private(set) var text = ""

    private static func display(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The decoder appends exact scalar/UTF-8 suffixes. A combining mark can
    /// extend the final grapheme, so compare UTF-8 rather than whole words or
    /// grapheme clusters. Only invisible edge whitespace is trimmed.
    static func canExtend(accepted: String, candidate: String) -> Bool {
        display(candidate).utf8.starts(with: display(accepted).utf8)
    }

    @discardableResult
    mutating func accept(_ cumulative: String) -> Bool {
        let next = Self.display(cumulative)
        guard next.utf8.count > text.utf8.count,
              Self.canExtend(accepted: text, candidate: next) else { return false }
        text = next
        return true
    }

    static func finalText(accepted: String, candidate: String?) -> String {
        guard let candidate, canExtend(accepted: accepted, candidate: candidate) else {
            return display(accepted)
        }
        return display(candidate)
    }
}
