import Foundation

/// Правило свайпа между чатом и «Обзором» (владелец 07.12.2026).
///
/// «Обзор» лежит под чатом, как экран возврата в `NavigationStack`: один свайп
/// вправо с корня чата вытягивает его из-под чата, и переход идёт за пальцем.
/// Вглубь стека чата свайп не трогаем — там закрывает системный возврат.
public enum SwipeNavigation {
    /// Минимальное смещение, которое считается свайпом. Распознаватель уже
    /// отсекает мелкие сдвиги, но правило проверяется и отдельно — на нём
    /// стоит тест, и оно не должно зависеть от настроек жеста.
    public static let minimumTranslation: CGFloat = 40

    /// Доля перехода (0 — чат, 1 — «Обзор») для текущего смещения пальца.
    /// nil — жест к этой паре экранов не относится.
    ///
    /// translation — смещение по X (положительное — слева направо).
    public static func progress(
        translation: CGFloat,
        width: CGFloat,
        isOverviewShown: Bool,
        chatPathIsEmpty: Bool
    ) -> CGFloat? {
        guard abs(translation) >= minimumTranslation, width > 0 else { return nil }
        if translation > 0 {
            // Вправо: только с корня чата и только когда «Обзор» закрыт.
            guard !isOverviewShown, chatPathIsEmpty else { return nil }
            return clamp(translation / width)
        }
        // Влево: только с открытого «Обзора».
        guard isOverviewShown else { return nil }
        return clamp(1 + translation / width)
    }

    /// Остаётся ли «Обзор» открытым после отпускания пальца: решает, куда
    /// дотянул жест, — как у системного возврата назад.
    public static func settlesOpen(progress: CGFloat) -> Bool {
        progress > 0.5
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }
}
