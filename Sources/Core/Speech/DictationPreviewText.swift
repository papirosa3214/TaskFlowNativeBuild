import Foundation

/// Накопленный текст живого превью: подтверждённое уже не меняется, плавающее
/// ещё может переписаться следующим окном.
///
/// Владелец 04.12.2026: промежуточные слова выходили кривыми и потом сами
/// исправлялись. Раньше каждый проход распознавал накопленный звук заново со
/// свежим декодером, и весь текст каждый раз собирался с нуля — отсюда скачки.
/// Теперь `SlidingWindowAsrManager` копит токены и сам делит текст на
/// подтверждённый и плавающий; здесь остаётся склейка, которую можно проверить
/// host-тестом без iOS (`Tools/test_dictation_preview.py`).
///
/// Логика нарочно тупая: никакой «умной» правки текста. Пустое плавающее не
/// стирает подтверждённое, а пустое подтверждённое не добавляет лишнего
/// пробела — и всё.
public struct DictationPreviewText: Equatable {
    /// Уже подтверждённое окном: не переписывается следующими проходами.
    public var confirmed: String = ""
    /// Плавающее: последнее окно, может смениться следующим.
    public var volatile: String = ""

    public init(confirmed: String = "", volatile: String = "") {
        self.confirmed = confirmed
        self.volatile = volatile
    }

    /// Что показывать на экране: подтверждённое, затем плавающее, по одному
    /// пробелу. Уже обрезанное по краям, чтобы не давать двойных пробелов.
    public var display: String {
        let head = confirmed.trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = volatile.trimmingCharacters(in: .whitespacesAndNewlines)
        if head.isEmpty { return tail }
        if tail.isEmpty { return head }
        return head + " " + tail
    }

    /// Есть ли что показывать: пустая склейка не должна затирать уже
    /// показанный текст на паузе между словами.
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
