import Foundation

/// Куда ведёт горизонтальный свайп (владелец 05.12.2026).
///
/// Раньше свайп слева направо всегда открывал «Обзор» — даже из открытой
/// переписки роли. Владелец: «из роли свайпаю — не попадаю в раздел чатов,
/// а сразу в обзор». Правило теперь такое:
///   • внутри стека чата сначала возвращаемся в его корень;
///   • на корне чата — открываем «Обзор», на корне «Обзора» — закрываем;
///   • внутри стека «Обзора» ничего не делаем: там работает системный
///     свайп-назад самого `NavigationStack`.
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
    /// стоит тест, и оно не должно зависеть от настроек жеста.
    public static let minimumTranslation: CGFloat = 40

    /// translation — смещение по X (положительное — слева направо).
    public static func target(
        translation: CGFloat,
        isOverviewShown: Bool,
        chatPathIsEmpty: Bool,
        overviewPathIsEmpty: Bool
    ) -> SwipeNavigationTarget {
        guard abs(translation) >= minimumTranslation else { return .none }
        if translation > 0 {
            if !isOverviewShown {
                return chatPathIsEmpty ? .showOverview : .backToChatRoot
            }
            return .none
        }
        guard translation < 0, isOverviewShown else { return .none }
        // Вложенный экран «Обзора» закрывает сам NavigationStack своим
        // свайпом-назад. Свой переход здесь дал бы двойной шаг — раздел
        // закрывался и «Обзор» уезжал в чат одним жестом (владелец 05.12.2026).
        return overviewPathIsEmpty ? .hideOverview : .none
    }
}
