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

    private var phrase: [String] = []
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
        phrase = words
        if words.count > released {
            queue(words[released...])
        }
    }

    /// Забрать слова, которым пора появиться. `now` — монотонное время.
    mutating func release(at now: TimeInterval) -> [String] {
        if !started {
            started = true
            lastRelease = now
        }
        var out: [String] = []
        while let next = pending.first, now - lastRelease >= interval {
            out.append(next)
            pending.removeFirst()
            released += 1
            // Шаг накапливаем, а не привязываем к now: при рывке ASR слова
            // всё равно выходят ровно, а не пачкой за один кадр.
            lastRelease += interval
        }
        return out
    }

    /// Сброс к новому дублю диктовки.
    mutating func reset() {
        phrase = []
        pending = []
        released = 0
        started = false
        lastRelease = 0
    }

    // MARK: - внутреннее

    private var pending: [String] = []

    private mutating func queue(_ slice: ArraySlice<String>) {
        pending = Array(slice)
    }
}
