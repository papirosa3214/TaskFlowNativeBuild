import CoreGraphics

/// Доводчик только для верхнего ряда ролей. Поиск остаётся закреплённым,
/// а обычная прокрутка списка за пределами ряда не меняется.
struct ChatStoriesScrollPolicy {
    var rowHeight: CGFloat
    var limit: CGFloat? = nil

    /// Верхняя секция слушает расстояние под пальцем, а не конец инерции.
    /// Скорость лишь плавно сдвигает порог: короткий бросок не открывает
    /// стопку, а почти задвинутый ряд уже не отскакивает обратно.
    func gestureTarget(projected: CGFloat, start: CGFloat, release: CGFloat,
                       speed: CGFloat, wasExpanded: Bool) -> CGFloat {
        guard rowHeight > 0 else { return projected }
        let bounded = min(max(0, projected), limit ?? .greatestFiniteMagnitude)
        if release >= rowHeight {
            // Обычная инерция списка выше по ленте сохраняется, но вниз
            // сама не может вытащить аватарки из шапки.
            if start >= rowHeight || release >= rowHeight + 20 {
                return max(rowHeight, bounded)
            }
            return rowHeight
        }
        let fraction = max(release, 0) / rowHeight
        let flick = min(1, max(0, (abs(speed) - 300) / 800))
        let threshold = wasExpanded ? 0.66 + 0.14 * flick : 0.43 - 0.12 * flick
        return fraction < threshold ? 0 : rowHeight
    }

}

enum ChatStoriesMode {
    case compact, expanded

    static func settled(offset: CGFloat, rowHeight: CGFloat) -> Self? {
        guard rowHeight > 2 else { return nil }
        if offset <= 1 { return .expanded }
        if offset >= rowHeight - 1 { return .compact }
        return nil
    }
}

/// Стартовое положение выставляется один раз и никогда после касания пользователя.
struct ChatStoriesInitialPlacement {
    private var finished = false

    mutating func yieldToUser() { finished = true }

    mutating func takeTarget(offset: CGFloat, spare: CGFloat, rowHeight: CGFloat, mode: ChatStoriesMode) -> CGFloat? {
        guard !finished, rowHeight > 0 else { return nil }
        if mode == .expanded {
            finished = true
            return offset > 1 ? 0 : nil
        }
        if offset >= rowHeight - 1 {
            finished = true
            return nil
        }
        // Измерять фактически доступный ход: новая вставка ещё может не попасть в layout.
        guard spare >= rowHeight else { return nil }
        finished = true
        return rowHeight
    }
}

/// Два представления ряда разделяют один прогресс, без двоичного переключения на краю.
enum ChatStoriesHandoff {
    static let distance: CGFloat = 18

    static func rowOpacity(offset: CGFloat, progress: CGFloat, reduceMotion: Bool) -> CGFloat {
        if reduceMotion { return progress >= 0.5 ? 1 : 0 }
        let t = min(1, max(0, 1 - offset / distance))
        return t * t * (3 - 2 * t)
    }
}

/// Последняя фаза пути из раскрытого ряда к аватаркам в нативной шапке.
enum ChatStoriesDock {
    private static let meet: CGFloat = 0.08

    static func lift(progress: CGFloat) -> CGFloat { smooth((0.5 - progress) / (0.5 - meet)) }

    // Пока координаты и масштаб не совпали, нативная стопка не проступает.
    static func toolbarOpacity(progress: CGFloat) -> CGFloat { smooth((meet - progress) / meet) }

    private static func smooth(_ value: CGFloat) -> CGFloat {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
}

/// Какая копия общей аватарки сейчас попадает на экран.
struct ChatStoriesAvatarLayers {
    let row: CGFloat
    let flight: CGFloat
    let toolbar: CGFloat

    init(offset: CGFloat, progress: CGFloat, reduceMotion: Bool) {
        let rowAlpha = ChatStoriesHandoff.rowOpacity(offset: offset, progress: progress, reduceMotion: reduceMotion)
        let dockAlpha = ChatStoriesDock.toolbarOpacity(progress: reduceMotion ? rowAlpha : progress)
        // Два полупрозрачных изображения не дают непрозрачный кадр:
        // фон просвечивает. Меняем слой только внутри зоны совпадающих поз.
        row = rowAlpha >= 0.5 ? 1 : 0
        toolbar = row == 0 && dockAlpha >= 0.5 ? 1 : 0
        flight = 1 - row - toolbar
    }
}

/// Геометрическая компенсация панели при потяге от свёрнутого ряда.
enum ChatStoriesSearchSlack {
    static func lag(pull: CGFloat) -> CGFloat {
        let hold: CGFloat = 9
        let caughtUp: CGFloat = 52
        guard pull > 0, pull < caughtUp else { return 0 }
        if pull <= hold { return pull }
        let t = (pull - hold) / (caughtUp - hold)
        let catchUp = t * t * (3 - 2 * t)
        return pull * (1 - catchUp)
    }
}

/// Геометрия поиска вынесена из SwiftUI, чтобы проверить упор без симулятора.
struct ChatSearchCompression {
    let offset: CGFloat
    let rowHeight: CGFloat
    let topGap: CGFloat
    var fieldHeight: CGFloat = 40
    var collapseDistance: CGFloat = 60
    private var travel: CGFloat { max(0, offset - rowHeight) }
    var fraction: CGFloat { min(1, travel / max(1, collapseDistance)) }
    // Сопротивление в начале, затем явное сплющивание: палец не уносит поле под шапку.
    // Харнесс 07.12.2026: третья степень вместо квадрата — первые две трети
    // хода поле почти не сжимается, и упирается оно упруго, а не «сдаётся».
    var visibleHeight: CGFloat { max(0, fieldHeight * (1 - fraction * fraction * fraction)) }
    var translation: CGFloat { travel }
    var opacity: Double { Double(min(1, max(0, (1 - fraction) / 0.2))) }
}


/// Насколько кружки отстают от поля поиска: «верёвочка» между ними
/// (владелец 07.12.2026: «хочу оттягивать чуть-чуть, а аватарки пусть идут за
/// полем резиново, не сразу»). Поле едет от первого миллиметра, кружки —
/// после `slack` точек движения ленты.
struct StoryAvatarProgress {
    static let slack: CGFloat = 26

    /// 0 — кружки в стопке, 1 — в ряду. `offset` — прокрутка ленты от верха
    /// (0 — ряд раскрыт, `rowHeight` — спрятан).
    static func progress(offset: CGFloat, rowHeight: CGFloat, slack: CGFloat = StoryAvatarProgress.slack) -> CGFloat {
        guard rowHeight > 0 else { return 1 }
        // Лента у «спрятано» — кружки стоят: сначала выбирается верёвка.
        let travel = max(0, rowHeight - offset - slack)
        let span = max(1, rowHeight - slack)
        let linear = min(1, max(0, travel / span))
        // Мягкое начало после выбора слабины, без отдельной анимации.
        let ramp: CGFloat = 0.25
        guard linear < ramp else { return linear }
        let t = linear / ramp
        return ramp * t * t * (2 - t)
    }
}


/// Порядок только верхнего ряда; статус работы приходит с сервера.
struct ChatStoriesOrder {
    static func resolved(_ ids: [String], working: Set<String>, stored: String) -> [String] {
        let available = Set(ids)
        var seen = Set<String>()
        let manual = stored.split(separator: ",").map(String.init).filter {
            available.contains($0) && seen.insert($0).inserted
        }
        guard !manual.isEmpty else { return activeFirst(ids, working: working) }
        return manual + ids.filter { !seen.contains($0) }
    }

    static func activeFirst(_ ids: [String], working: Set<String>) -> [String] {
        ids.filter { working.contains($0) } + ids.filter { !working.contains($0) }
    }
}
