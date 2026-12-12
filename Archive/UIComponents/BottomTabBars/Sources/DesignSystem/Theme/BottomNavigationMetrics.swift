import SwiftUI

/// Геометрия нижней навигации (`.nt-tabbar-menu` + AnimatedTabBar.tsx) — самая
/// узнаваемая часть интерфейса, числа сняты буквально, ничего не додумано.
/// Горб — убран владельцем 27.08.2026, панель ровная (см. компонент `TFTabBar`
/// в `Navigation/TFTabBar.swift` — имя этого enum'а с суффиксом `Metrics`,
/// чтобы не конфликтовать с ним, как и у `TFButtonMetrics` выше).
public enum TFTabBarMetrics {
    /// 56 pt surface plus 4 pt vertical padding on either side.
    public static let heightCompact: CGFloat = 64
    /// Reference canvas for the navigation glyphs.
    public static let tabIconSize: CGFloat = 32
    /// Outer mounting base of each navigation key.
    public static let tabPlateSize: CGFloat = 56
    /// Glyph inside the round creation key.
    public static let iconSize: CGFloat = 28
    public static let bubbleSize: CGFloat = 44
    public static let bubbleColor = Color.white.opacity(0.1)
    /// Creation key matches the four navigation keys in outer diameter.
    public static let createButtonSize: CGFloat = 56
    public static let itemVerticalPadding: CGFloat = 4
}

/// Меню «что создать» (`CreateMenu.tsx`) — всплывающая карточка над центральной
/// кнопкой, НЕ боковой веер (FanMenu — легаси, не используется, MOBILE_NAV_STYLE="tabbar").
/// Имя с суффиксом `Metrics` — сам компонент `TFCreateMenu` в `Navigation/TFTabBar.swift`.
public enum TFCreateMenuMetrics {
    public static let width: CGFloat = 232
    public static let itemIconSlot: CGFloat = 32
    public static let itemIconSlotRadius: CGFloat = 12
    public static let itemIconSize: CGFloat = 18
    public static let itemPaddingH: CGFloat = 16
    public static let itemPaddingV: CGFloat = 12
    public static let gapAboveTabBar: CGFloat = 8
}
