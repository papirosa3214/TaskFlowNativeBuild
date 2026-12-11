import SwiftUI
import UIKit
import ComponentsKit

/// Тема ComponentsKit из наших токенов (владелец 11.12.2026: «подключай
/// ComponentsKit с нашей темой»).
///
/// Библиотека берёт все цвета, радиусы и шрифты из одного `Theme.current`
/// (Sources/ComponentsKit/Theme/Theme.swift, Layout.swift). Здесь это
/// единственное место, где чужие компоненты получают наш вид: ниже — перевод
/// `TF*` в `UniversalColor`/`UniversalFont`, а не второй набор цветов.
///
/// Вызывается один раз на старте приложения (`TaskFlowApp.init`). Виджеты
/// ленты этот код не используют: они по-прежнему рисуются своими видами.
enum ComponentsKitTheme {
    static func install() {
        var theme = ComponentsKit.Theme()

        theme.colors.background = color(.tfBackground)
        theme.colors.secondaryBackground = color(.tfCard)
        theme.colors.foreground = color(.tfChatText)
        theme.colors.secondaryForeground = color(.tfSub)
        theme.colors.content1 = color(.tfTile)
        theme.colors.content2 = color(.tfGroupedCard)
        theme.colors.content3 = color(.tfFieldDark)
        theme.colors.content4 = color(.tfStroke)
        theme.colors.divider = color(.tfStroke)
        theme.colors.primary = component(.tfChatText, contrast: .tfBackground)
        theme.colors.accent = component(.tfBlue, contrast: .tfBackground)
        theme.colors.success = component(.tfGreen, contrast: .tfBackground)
        theme.colors.warning = component(.tfOrange, contrast: .tfBackground)
        theme.colors.danger = component(.tfRed, contrast: .tfBackground)

        theme.layout.componentRadius = .init(small: TFRadius.sm, medium: TFRadius.md, large: TFRadius.lg)
        theme.layout.containerRadius = .init(small: TFRadius.lg, medium: TFRadius.xl, large: TFRadius.sheet)
        theme.layout.borderWidth = .init(small: TFBorder.width, medium: TFBorder.width, large: TFBorder.width)

        // Шрифты: те же ступени, что у остального интерфейса. ComponentsKit
        // ждёт конкретный размер, поэтому базовые кегли берём из шрифтовых
        // групп приложения, а не из магических чисел.
        let body = TFTextStyle.body.baseSize
        let caption = TFTextStyle.caption.baseSize
        theme.layout.typography = .init(
            headline: .init(
                small: .system(size: body + 1, weight: .semibold),
                medium: .system(size: body + 3, weight: .semibold),
                large: .system(size: body + 6, weight: .semibold)
            ),
            body: .init(
                small: .system(size: caption, weight: .regular),
                medium: .system(size: body, weight: .regular),
                large: .system(size: body + 2, weight: .regular)
            ),
            button: .init(
                small: .system(size: caption, weight: .medium),
                medium: .system(size: body, weight: .medium),
                large: .system(size: body + 2, weight: .medium)
            ),
            caption: .init(
                small: .system(size: caption - 1, weight: .regular),
                medium: .system(size: caption, weight: .regular),
                large: .system(size: caption + 1, weight: .regular)
            )
        )

        ComponentsKit.Theme.current = theme
    }

    /// Наш динамический цвет (`UIColor` с trait-вариантами) — как есть, чтобы
    /// светлая и тёмная тема переключались системой, а не нами.
    private static func color(_ value: Color) -> UniversalColor {
        .universal(.uiColor(UIColor(value)))
    }

    private static func component(_ main: Color, contrast: Color) -> ComponentColor {
        ComponentColor(main: color(main), contrast: color(contrast))
    }
}
