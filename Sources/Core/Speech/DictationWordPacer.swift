import Foundation

/// Очередь показа ASR: короткий хвост идёт обычным шагом, длинный
/// догоняет речь без выдачи нескольких слов за один кадр.
/// Уже выпущенный префикс сверяется с каждым обновлением ASR в композере.
struct DictationWordPacer {
    /// Шаг выдачи, секунды: примерно как речь — не пачками.
    var interval: TimeInterval

    private var released = 0
    private var lastRelease: TimeInterval
    private var started = false

    init(interval: TimeInterval = GlyphFlight.wordStep) {
        self.interval = interval
        self.lastRelease = 0
    }

    /// Сколько слов уже отдано наружу.
    var releasedCount: Int { released }

    /// Сокращение гипотезы сокращает и выпущенный префикс.
    mutating func update(with words: [String]) {
        released = min(released, words.count)
        pending = Array(words.dropFirst(released))
    }

    /// Забрать слова, которым пора появиться. `now` — монотонное время.
    mutating func release(at now: TimeInterval) -> [String] {
        guard now.isFinite, !pending.isEmpty else { return [] }
        let normalStep = interval.isFinite && interval > 0 ? interval : GlyphFlight.wordStep
        // Около 0,6 с на накопленный хвост; нижняя граница совпадает с тактом UI.
        let step = min(normalStep, max(0.06, 0.6 / Double(pending.count)))
        guard !started || now - lastRelease >= step else { return [] }
        started = true
        lastRelease = now
        released += 1
        // Пауза ASR/кадра не создаёт долг: один запуск — одно слово.
        return [pending.removeFirst()]
    }

    /// Сброс к новому дублю диктовки.
    mutating func reset() {
        pending = []
        released = 0
        started = false
        lastRelease = 0
    }

    // MARK: - внутреннее

    private var pending: [String] = []

}
