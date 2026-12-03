import Foundation

/// Когда можно перезапускать распознавание превью во время диктовки.
///
/// Живого стриминга у Parakeet TDT в этой сборке нет: `AsrManager` умеет только
/// распознать готовый буфер. Поэтому превью — это повторный проход по уже
/// записанному звуку, и его нельзя запускать на каждый tap микрофона: 25
/// проходов в секунду сожгут ANE и батарею ради текста, который всё равно
/// устареет через 40 мс.
///
/// Правило простое и проверяемое без iOS: не чаще, чем раз в `interval`,
/// только если накопилось хотя бы `minimumNewSamples` нового звука и
/// предыдущий проход уже закончился. Логика вынесена отдельно, чтобы её
/// покрывал host-тест, а не симулятор.
public struct DictationPartialPolicy {
    /// Минимальный шаг между проходами, секунды.
    public var interval: TimeInterval
    /// Сколько новых сэмплов должно накопиться, чтобы проход имел смысл.
    public var minimumNewSamples: Int
    /// Дольше этого превью не обновляем: диктовка «на абзац» кончилась раньше,
    /// а если человек говорит минуту — пусть лучше экономится батарея.
    public var maximumDuration: TimeInterval

    private var lastPassAt: TimeInterval
    private var lastSampleCount: Int
    private var startedAt: TimeInterval?

    public init(
        interval: TimeInterval = 0.7,
        minimumNewSamples: Int = 8000,
        maximumDuration: TimeInterval = 40
    ) {
        self.interval = interval
        self.minimumNewSamples = minimumNewSamples
        self.maximumDuration = maximumDuration
        self.lastPassAt = -1
        self.lastSampleCount = 0
    }

    /// Начать новую диктовку: обнулить историю троттлинга.
    public mutating func start(at now: TimeInterval) {
        lastPassAt = -1
        lastSampleCount = 0
        startedAt = now
    }

    /// Пора ли снова распознавать превью.
    public func shouldRun(now: TimeInterval, sampleCount: Int, isRunning: Bool, sampleRate: Double) -> Bool {
        guard !isRunning else { return false }
        guard sampleCount > 0, sampleRate > 0 else { return false }
        if let startedAt, now - startedAt > maximumDuration { return false }
        if lastPassAt >= 0, now - lastPassAt < interval { return false }
        return sampleCount - lastSampleCount >= minimumNewSamples
    }

    /// Запомнить, что проход запущен на таком количестве сэмплов.
    public mutating func markRan(now: TimeInterval, sampleCount: Int) {
        lastPassAt = now
        lastSampleCount = sampleCount
    }

    public mutating func reset() {
        lastPassAt = -1
        lastSampleCount = 0
        startedAt = nil
    }
}

/// Разбор частичного текста на слова с устойчивой идентичностью.
///
/// ASR отдаёт всю фразу заново на каждом проходе, поэтому вид не может просто
/// перерисовать список: уже показанные слова обязаны остаться на месте, иначе
/// каждые 0.7 с анимация начиналась бы сначала. Здесь считается, сколько слов
/// совпало с прошлым проходом — всё, что после этого, новое.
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
