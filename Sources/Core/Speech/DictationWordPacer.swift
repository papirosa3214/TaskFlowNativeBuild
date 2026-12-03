import Foundation

/// Пейсер слов: сырое распознавание приходит рывками (то пусто, то сразу
/// четыре слова), а наружу слова должны идти ровным темпом.
///
/// Договор простой: `update(with:)` — принять свежую фразу целиком (ASR
/// каждый раз отдаёт её заново), `release(at:)` — забрать слова, которым
/// пришло время показаться. Всё, что уже отдано, повторно не отдаётся:
/// пейсер помнит, сколько слов ушло наружу.
///
/// Логика отделена от UI и от движка, чтобы её можно было проверить без iOS.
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

    /// Принять новую версию фразы. Если ASR переписал сказанное раньше,
    /// отданное не отзываем: назад текст не правим, это делает финальный
    /// проход после остановки.
    mutating func update(with words: [String]) {
        pending = Array(words.dropFirst(released))
    }

    /// Забрать слова, которым пора появиться. `now` — монотонное время.
    mutating func release(at now: TimeInterval) -> [String] {
        guard now.isFinite, !pending.isEmpty else { return [] }
        let step = interval.isFinite && interval > 0 ? interval : GlyphFlight.wordStep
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
