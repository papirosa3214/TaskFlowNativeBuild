import CoreGraphics

/// Куда довести ленту чатов после отпускания пальца (владелец 13.11.2026:
/// «должна быть упругость… аватарки отбивали поле поиска… а то сопротивление
/// вообще нету и оно улетает всё резко»).
///
/// Ряд ролей и липкая полоска проектов не уезжают от одного флика: пока
/// палец не протянул ряд за `expandedReturnFraction`, лента возвращается в
/// раскрытое состояние, и ряд отбивается обратно к поиску. Задвигает его
/// только осознанная протяжка пальцем — дальше обычное прежнее поведение по
/// ближайшему краю.
///
/// Чистая логика без SwiftUI: считается и проверяется отдельно
/// (`python3 Tools/test_chats_scroll.py`).
struct ChatStoriesScrollPolicy {
    /// Высота раскрытого ряда ролей.
    var rowHeight: CGFloat
    /// Высота поля поиска: оно тоже доводится — либо видно целиком, либо
    /// сжато в ноль (как в Telegram, владелец 12.11.2026).
    var searchHeight: CGFloat
    /// Короткий список (добран пустым местом): дальше схлопнутого поиска он не
    /// уезжает — строки не прячутся под полоску проектов (владелец 12.11.2026).
    /// `nil` — список длинный, прокручивается как обычно.
    var limit: CGFloat? = nil
    /// Какая доля ряда должна уйти за верх, чтобы отпущенная лента его
    /// задвинула. Меньше — ряд отбивается назад.
    ///
    /// Харнесс 07.12.2026: одна ветка решала по этой доле, другая — по
    /// ближайшему краю; в полосе 0.5…0.7 они спорили, и отпущенный ряд
    /// дёргался. Теперь доля — единственное правило для раскрытого ряда.
    var expandedReturnFraction: CGFloat = 0.85
    var searchCommitFraction: CGFloat = 0.88

    /// Куда встанет лента, если её отпустить на смещении `y`.
    /// - Parameter wasExpanded: в момент отпускания ряд был виден больше чем
    ///   наполовину, то есть его ещё не задвинули пальцем.
    func target(offset y: CGFloat, wasExpanded: Bool, searchStart: CGFloat? = nil, searchRelease: CGFloat? = nil) -> CGFloat {
        // Когда палец уже вытянул ряд из-под шапки, решает положение
        // отпускания. Доводчик поиска не должен снова прятать аватарки,
        // даже если жест начался у полностью схлопнутого поиска.
        if rowHeight > 0, let release = searchRelease, release < rowHeight {
            let threshold = wasExpanded ? expandedReturnFraction : 0.5
            return release < rowHeight * threshold ? 0 : rowHeight
        }
        // Состояние поиска определяет пройденное пальцем расстояние,
        // а не рассчитанный системой инерционный конец прокрутки.
        if let start = searchStart, let release = searchRelease, searchHeight > 0,
           start >= rowHeight - 1 {
            let end = rowHeight + searchHeight
            if start < rowHeight + searchHeight / 2 {
                return release >= rowHeight + searchHeight * searchCommitFraction ? end : rowHeight
            }
            if release < rowHeight + searchHeight * (1 - searchCommitFraction) { return rowHeight }
            if release < end || y < end { return end }
        }
        if let limit, y > limit { return limit }
        if y <= 0 { return 0 }
        guard rowHeight > 0 else { return y }
        if y < rowHeight {
            // Флик не прячет ряд: его задвигает только палец, прошедший порог.
            // Раскрытый ряд возвращается при любом смещении меньше порога —
            // без второго правила «по половине», которое спорило с первым.
            if wasExpanded { return y < rowHeight * expandedReturnFraction ? 0 : rowHeight }
            return y < rowHeight / 2 ? 0 : rowHeight
        }
        if y < rowHeight + searchHeight {
            return y < rowHeight + searchHeight / 2 ? rowHeight : rowHeight + searchHeight
        }
        return y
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
        let hold: CGFloat = 5
        let caughtUp: CGFloat = 20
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
        return min(1, max(0, travel / span))
    }
}


/// Порядок только верхнего ряда; статус работы приходит с сервера.
struct ChatStoriesOrder {
    static func activeFirst(_ ids: [String], working: Set<String>) -> [String] {
        ids.filter { working.contains($0) } + ids.filter { !working.contains($0) }
    }
}
