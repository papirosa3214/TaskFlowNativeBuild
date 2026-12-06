import Foundation
import CoreGraphics

/// Куда ведёт законченный горизонтальный свайп (владелец 06.12.2026).
///
/// Геометрия — как в ChatGPT/Claude: чат — главный экран, «Обзор» лежит
/// справа за краем и въезжает при свайпе влево; слева остаётся полоска чата
/// шириной `strip` (≈20%). Поэтому знаки такие:
///   • влево (translation < 0) на корне чата — открыть «Обзор»;
///   • вправо (translation > 0) на корне «Обзора» — закрыть его;
///   • внутри стека — сначала возврат в корень (системный свайп остаётся
///     за NavigationStack); вправо внутри чата ничего не делает.
public enum SwipeNavigationTarget: Equatable {
    case backToChatRoot
    case backToOverviewRoot
    case showOverview
    case hideOverview
    case none
}

public enum SwipeNavigation {
    /// Минимальное смещение, которое считается свайпом. Распознаватель уже
    /// отсекает мелкие сдвиги, но правило проверяется и отдельно — на нём
    /// стоял тест, и оно не должно зависеть от настроек жеста.
    public static let minimumTranslation: CGFloat = 40

    /// translation — смещение по X (положительное — слева направо).
    public static func target(
        translation: CGFloat,
        isOverviewShown: Bool,
        chatPathIsEmpty: Bool,
        overviewPathIsEmpty: Bool
    ) -> SwipeNavigationTarget {
        guard abs(translation) >= minimumTranslation else { return .none }
        if translation < 0 {
            if !isOverviewShown {
                return chatPathIsEmpty ? .showOverview : .backToChatRoot
            }
            return .none
        }
        guard translation > 0, isOverviewShown else { return .none }
        // Вложенный экран «Обзора» закрывает сам NavigationStack своим
        // свайпом-назад. Свой переход здесь дал бы двойной шаг (владелец 05.12.2026).
        return overviewPathIsEmpty ? .hideOverview : .none
    }

    /// Доля открытия «Обзора» для живой геометрии: 0 — чат, 1 — «Обзор».
    /// `translation` — смещение пальца по X (влево отрицательное).
    /// При открытом «Обзоре» жест идёт в обратную сторону и считается от 1.
    public static func progress(
        translation: CGFloat,
        isOverviewShown: Bool,
        width: CGFloat,
        strip: CGFloat
    ) -> CGFloat {
        let travel = max(1, width - strip)
        let base: CGFloat = isOverviewShown ? 1 : 0
        // Влево (translation < 0) увеличивает открытие, вправо — уменьшает.
        let reached = base - translation / travel
        return min(1, max(0, reached))
    }

    /// Итог жеста по отпусканию пальца: открыть/закрыть или вернуть назад.
    /// `progress` — доля на момент отпускания, `velocityX` — скорость пальца.
    public static func settlesOpen(progress: CGFloat, velocityX: CGFloat) -> Bool {
        if velocityX < -400 { return true }
        if velocityX > 400 { return false }
        return progress >= 0.5
    }
}
