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
/// только если накопилось хотя бы `minimumNewDuration` секунд нового звука,
/// предыдущий проход уже закончился и превью вообще включено владельцем.
/// Логика вынесена отдельно, чтобы её покрывал host-тест, а не симулятор.
public struct DictationPartialPolicy {
    /// Минимальный шаг между проходами, секунды. 0.4 с — владелец просил,
    /// чтобы слова появлялись по мере речи («каждые ~0.4-0.5 с»), а не после
    /// остановки; чаще — уже сожжённый ANE без видимой разницы.
    public var interval: TimeInterval
    /// Сколько НОВОГО звука должно накопиться, чтобы проход имел смысл.
    ///
    /// В секундах, а не в сэмплах: буфер микрофона приходит в родной частоте
    /// устройства (обычно 48 кГц), а тест/другой источник могли бы отдавать
    /// 16 кГц — «5000 сэмплов» означало бы то 0.1 с, то 0.3 с. В сэмплы это
    /// переводит `requiredNewSamples(sampleRate:)`.
    public var minimumNewDuration: TimeInterval
    /// Дольше этого превью не обновляем: диктовка «на абзац» кончилась раньше,
    /// а если человек говорит минуту — пусть лучше экономится батарея.
    public var maximumDuration: TimeInterval
    /// Пауза между проходами после серии ошибок распознавания. Ошибки не
    /// должны ни залипать навсегда, ни крутить ANE вхолостую: после
    /// `maximumFailuresBeforeBackoff` провалов подряд шаг растягивается до
    /// этой величины, первый успешный проход возвращает обычный `interval`.
    public var failureBackoff: TimeInterval
    /// Сколько провалов подряд терпим на обычном шаге.
    public var maximumFailuresBeforeBackoff: Int

    private var lastPassAt: TimeInterval
    private var lastSampleCount: Int
    /// Сколько было сэмплов ДО последнего `markRan` — чтобы упавший проход не
    /// «съедал» накопленный звук.
    private var sampleCountBeforeLastPass: Int
    private var startedAt: TimeInterval?
    private var consecutiveFailures: Int

    public init(
        interval: TimeInterval = 0.4,
        minimumNewDuration: TimeInterval = 0.25,
        maximumDuration: TimeInterval = 40,
        failureBackoff: TimeInterval = 1.2,
        maximumFailuresBeforeBackoff: Int = 3
    ) {
        self.interval = interval
        self.minimumNewDuration = minimumNewDuration
        self.maximumDuration = maximumDuration
        self.failureBackoff = failureBackoff
        self.maximumFailuresBeforeBackoff = maximumFailuresBeforeBackoff
        self.lastPassAt = -1
        self.lastSampleCount = 0
        self.sampleCountBeforeLastPass = 0
        self.startedAt = nil
        self.consecutiveFailures = 0
    }

    /// Начать новую диктовку: обнулить историю троттлинга.
    ///
    /// `startedAt` появляется только здесь, поэтому движок обязан звать
    /// `reset()` ДО `start(at:)`: раньше было наоборот, и `reset` затирал
    /// окно `maximumDuration` — превью не замирало никогда.
    public mutating func start(at now: TimeInterval) {
        lastPassAt = -1
        lastSampleCount = 0
        sampleCountBeforeLastPass = 0
        startedAt = now
        consecutiveFailures = 0
    }

    /// Текущий шаг с учётом серии провалов.
    public var effectiveInterval: TimeInterval {
        consecutiveFailures >= maximumFailuresBeforeBackoff
            ? max(interval, failureBackoff)
            : interval
    }

    /// Сколько сэмплов нового звука нужно при такой частоте дискретизации.
    public func requiredNewSamples(sampleRate: Double) -> Int {
        guard sampleRate > 0 else { return Int.max }
        return max(1, Int((minimumNewDuration * sampleRate).rounded(.up)))
    }

    /// Пора ли снова распознавать превью.
    ///
    /// `isEnabled` — флаг владельца «слова расшифровываются сразу»: выключен,
    /// значит проходов нет вовсе, работает обычная батч-диктовка.
    public func shouldRun(
        now: TimeInterval,
        sampleCount: Int,
        isRunning: Bool,
        sampleRate: Double,
        isEnabled: Bool = true
    ) -> Bool {
        guard isEnabled else { return false }
        guard !isRunning else { return false }
        guard sampleCount > 0, sampleRate > 0 else { return false }
        if let startedAt, now - startedAt > maximumDuration { return false }
        if lastPassAt >= 0, now - lastPassAt < effectiveInterval { return false }
        return sampleCount - lastSampleCount >= requiredNewSamples(sampleRate: sampleRate)
    }

    /// Запомнить, что проход запущен на таком количестве сэмплов.
    public mutating func markRan(now: TimeInterval, sampleCount: Int) {
        sampleCountBeforeLastPass = lastSampleCount
        lastPassAt = now
        lastSampleCount = sampleCount
    }

    /// Проход упал. Звук не считается израсходованным: `lastSampleCount`
    /// откатывается к состоянию до `markRan`, поэтому следующий проход не
    /// требует ещё `minimumNewDuration` секунд сверху — иначе каждая ошибка
    /// молча съедала бы кусок речи и превью отставало бы всё сильнее.
    public mutating func markFailed(now: TimeInterval) {
        lastPassAt = now
        lastSampleCount = sampleCountBeforeLastPass
        consecutiveFailures += 1
    }

    /// Проход прошёл: серию провалов сбрасываем, обычный шаг возвращается.
    public mutating func markSucceeded() {
        consecutiveFailures = 0
    }

    /// Диагностика для лога, не правило.
    public var failureCount: Int { consecutiveFailures }

    public mutating func reset() {
        lastPassAt = -1
        lastSampleCount = 0
        sampleCountBeforeLastPass = 0
        startedAt = nil
        consecutiveFailures = 0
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
