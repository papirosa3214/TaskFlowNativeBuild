import SwiftUI

/// Палитра TaskFlow: тёмная ветка из spec/DESIGN-TOKENS.md §1, светлая — с проверкой контраста.
///
/// Поверхности и смысловые акценты адаптируются к выбранной теме.
/// Светлые акценты темнее для читаемых подписей на белых/серых поверхностях.
/// Выбор задаётся AppAppearance на уровне сцены; системные компоненты
/// получают ту же тему без собственных подложек и имитаций.
public extension Color {
    /// Строит динамический цвет: разные hex для тёмной/светлой темы, как в web `:root[data-theme]`.
    private static func dynamic(dark: String, light: String) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
        })
    }

    // MARK: Поверхность (переключается темой)

    /// Фон экрана, самый нижний слой глубины.
    static let tfBackground = dynamic(dark: "#000000", light: "#f4f4f5")
    /// Основная подложка карточки.
    static var tfCard: Color { cardColors.card }
    /// Вложенная подложка.
    static var tfCard2: Color { cardColors.nested }
    /// Глубокая подложка карточек чата и секций настроек, не полей.
    static var tfCardDeep: Color { cardColors.deep }

    /// Группа строк: та же тёмная заливка, что в настройках; белая в светлой теме.
    static var tfGroupedCard: Color { cardColors.grouped }

    private typealias CardColors = (card: Color, nested: Color, deep: Color, grouped: Color)

    private static let cardRamp: [CardColors] = TFCardTone.range.map { base in
        let tone = TFCardTone(base: base)
        let deep = tone.hex(.deep)
        return (
            dynamic(dark: tone.hex(.card), light: "#ffffff"),
            dynamic(dark: tone.hex(.nested), light: "#ececee"),
            dynamic(dark: deep, light: "#f7f7f7"),
            dynamic(dark: deep, light: "#ffffff")
        )
    }

    private static var cardColors: CardColors {
        cardRamp[TFCardTonePreferences.shared.tone.base - TFCardTone.range.lowerBound]
    }

    /// Нейтральная заливка самого контрола, бейджа или аватара, а не его окружения.
    static let tfFixedNeutral = dynamic(dark: "#242424", light: "#ffffff")
    static let tfFixedNeutralRaised = dynamic(dark: "#2b2b2b", light: "#ececee")

    /// Обычное поле ввода сохраняет прежний фон при регулировке карточек.
    static let tfFieldOnCard = tfFixedNeutral
    /// Поле ввода в форме рутины: почти чёрная поверхность, отличие от фона
    /// минимальное (владелец 30.10.2026: «чуть-чуть отличается от чёрного»).
    static let tfFieldDark = dynamic(dark: "#101010", light: "#f7f7f7")
    /// Плитка внутри тёмной карточки чата — варианты ответа, поле ввода
    /// (владелец 06.11.2026, образец карточки вопроса): на тон светлее
    /// `tfFieldDark`, без рамки.
    static let tfTile = dynamic(dark: "#1a1a1a", light: "#ececee")

    // MARK: Карточка плана в списках (макет `task-plan-card.html`, 19.11.2026)

    /// Дорожка полосы шага на карточке плана. Владелец 19.11.2026: дорожка
    /// темнЕе подложки карточки (`tfCard`), чтобы полоса читалась как
    /// углубление, а не как ещё одна плашка.
    static let tfPlanTrack = dynamic(dark: "#1b1b1b", light: "#e6e6e9")
    /// Заливка интервала захода (владелец 20.11.2026: пилюля плотная, не
    /// «воздушная»): сплошной серый. Прежняя полупрозрачная заливка просвечивала
    /// там, где полосы касались друг друга.
    static let tfPlanFill = dynamic(dark: "#3d3d40", light: "#c9c9ce")
    /// Идущий заход — сплошной тёмно-зелёный.
    static let tfPlanFillWorking = dynamic(dark: "#17594b", light: "#a9d8cc")

    /// Кромка такого поля: тонкая тёмно-красная в тёмной теме.
    static let tfFieldBorder = dynamic(dark: "#5A241F", light: "#dcdcdc")
    /// Край кнопки и её окантовка: тёмно-красный (владелец 03.11.2026 —
    /// градиент «по краям красный, к середине серый»).
    static let tfButtonEdge = dynamic(dark: "#5A241F", light: "#a83a30")
    /// Основной текст, активная иконка таббара. Тон в тёмной теме выбирает
    /// владелец в «Настройках → Внешний вид» (28.10.2026), поэтому цвет читает
    /// сохранённый выбор при каждой отрисовке: `static let` так не умеет.
    static var tfText: Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(hex: TFTextTone.saved.hex)
                : UIColor(hex: "#171717")
        })
    }

    /// Основной текст содержимого чата. Шапка, кнопки и панель ввода
    /// остаются на `tfText`; этот токен — только для ленты и её вложений.
    static var tfChatText: Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(hex: TFTextTone.saved(for: .chat).hex)
                : UIColor(hex: "#171717")
        })
    }

    /// Текст и символы ПОВЕРХ цветных плашек (акцентная кнопка, аватар, бейдж):
    /// подложка там всегда цветная, светлая тема тёмный текст сделала бы нечитаемым —
    /// поэтому берём выбранный тон напрямую, без переключения по теме.
    static var tfPaper: Color {
        TFTextTone.saved.color
    }

    /// Вторичный текст (подписи, второй уровень важности).
    static let tfSub = dynamic(dark: "#a6a6a6", light: "#424242")
    /// Приглушённые подписи и неактивные иконки; текст остаётся читаемым.
    static let tfDim = dynamic(dark: "#949494", light: "#4e4e4e")

    /// Единственная граница/разделитель — полупрозрачная белая (тёмная) / чёрная (светлая), не сплошной цвет.
    static let tfStroke = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.09)
            : UIColor.black.withAlphaComponent(0.09)
    })

    /// Системный вторичный/третичный тон в тёмной теме; читаемая подпись в светлой.
    static let tfReadableSecondary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.secondaryLabel.resolvedColor(with: trait)
            : UIColor(Color.tfSub).resolvedColor(with: trait)
    })
    static let tfReadableTertiary = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.tertiaryLabel.resolvedColor(with: trait)
            : UIColor(Color.tfDim).resolvedColor(with: trait)
    })
    /// Маленькие предупреждения: сохраняем прежнюю прозрачность только в тёмной теме.
    static let tfWarningText = Color(uiColor: UIColor { trait in
        UIColor(Color.tfOrange).resolvedColor(with: trait)
            .withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.8 : 1)
    })
    static let tfPickerArrow = Color(uiColor: UIColor { trait in
        UIColor(Color.tfDim).resolvedColor(with: trait)
            .withAlphaComponent(trait.userInterfaceStyle == .dark ? 0.35 : 1)
    })
    /// Вне текущего периода календаря: приглушаем только в тёмной теме.
    static func tfMutedText(darkOpacity: Double) -> Color {
        Color(uiColor: UIColor { trait in
            UIColor(Color.tfDim).resolvedColor(with: trait)
                .withAlphaComponent(trait.userInterfaceStyle == .dark ? darkOpacity : 1)
        })
    }

    /// Пользовательские цвета проектов/меток: сохраняем оттенок, затемняем только текст в светлой теме.
    /// Цвет API и заливки/аватары остаются исходными; целевой контраст текста ≥7:1 на tfCard2.
    static func tfReadableText(_ color: Color) -> Color {
        let card = UIColor(Color.tfCard2)
        return Color(uiColor: UIColor { trait in
            let resolved = UIColor(color).resolvedColor(with: trait)
            guard trait.userInterfaceStyle != .dark else { return resolved }
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
            guard resolved.getRed(&r, green: &g, blue: &b, alpha: &alpha) else { return UIColor(Color.tfText).resolvedColor(with: trait) }
            func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Double {
                func linear(_ v: CGFloat) -> Double {
                    let x = Double(v)
                    return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
                }
                return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
            }
            var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0
            card.resolvedColor(with: trait).getRed(&br, green: &bg, blue: &bb, alpha: nil)
            let maximum = (luminance(br, bg, bb) + 0.05) / 7 - 0.05
            var low: CGFloat = 0, high: CGFloat = 1
            if luminance(r, g, b) > maximum {
                for _ in 0 ..< 16 {
                    let middle = (low + high) / 2
                    if luminance(r * middle, g * middle, b * middle) <= maximum {
                        low = middle
                    } else {
                        high = middle
                    }
                }
            } else {
                low = 1
            }
            return UIColor(red: r * low, green: g * low, blue: b * low, alpha: 1)
        })
    }

    // MARK: Акценты (тот же смысл и тон, адаптивная контрастность)

    /// Единственный акцент приложения — активная вкладка/пункт, «сегодня», просрочка, удаление.
    /// Как заливку под белый текст НЕ использовать — контраст 4.08:1, ниже нормы 4.5. См. `tfRedSolid`.
    static let tfRed = dynamic(dark: "#e44332", light: "#c53426")
    /// Заливка ИМЕННО под белый текст 15px/600 (`Button variant="primary"`) — контраст 4.67:1.
    static let tfRedSolid = Color(hex: "#d63a28")
    /// Приоритет P2, предупреждения.
    static let tfOrange = dynamic(dark: "#ff9a14", light: "#945200")
    /// Высокая загрузка ресурсов: аппаратных и окна контекста; не общий цвет предупреждений.
    static let tfMachineHighLoad = dynamic(dark: "#ff691f", light: "#b23e00")
    /// Прикладной цвет меток/категорий.
    static let tfPink = dynamic(dark: "#ff7a8a", light: "#b32a55")
    /// Приоритет P3, статус «на проверке».
    static let tfBlue = dynamic(dark: "#4a9fd8", light: "#246da3")
    /// Прикладной цвет меток/категорий.
    static let tfPurple = dynamic(dark: "#a78bfa", light: "#7353b6")
    /// Прикладной цвет; маркер-выделитель в заметках.
    static let tfYellow = dynamic(dark: "#f7d038", light: "#7b6500")
    /// Ошибки, «агент пропал» — тревожное состояние, не путать с `tfRed`-акцентом.
    static let tfCoral = dynamic(dark: "#ff6b6b", light: "#bc3342")
    /// Статус «в работе» (агент), единый зелёный/бирюзовый акцент состояния.
    static let tfTeal = dynamic(dark: "#35b8a3", light: "#147466")
    /// Статус «готово». 11.12.2026 владелец: прежний #15937e читался как
    /// тёмно-бирюзовый и сливался с `tfTeal` (#35b8a3) — «готово» и «в работе»
    /// в одном виджете выглядели одинаково. Здесь настоящий зелёный: в тёмной
    /// теме светлее и заметно зеленее, в светлой — тёмный, читаемый на белом.
    static let tfGreen = dynamic(dark: "#2fa36b", light: "#0f7a4a")

    /// 30.09.2026, владелец: промежуточный тон (#1D1D1D) между `tfBackground`
    /// и `tfCard` давал видимую полосу там, где фон списка внутри шторки не
    /// докрашивает до края (например, в зазоре `.listSectionSpacing` между
    /// секциями карточки задачи) — сквозь эту прореху проступал именно этот,
    /// более светлый оттенок шторки. Уравнен с `tfBackground`: шторка и
    /// список внутри неё теперь один и тот же цвет, и утечка фона нигде не
    /// видна, даже там, где сама прореха в вёрстке не найдена и не закрыта.
    /// Было отдельным hex (#1D1D1D) — до этого его же 02.09.2026 консолидировали
    /// из трёх разных мест (`RootShellView`, прежний экран «Сегодня», `TaskDetailScreen`).
    static let tfSheetBackground = tfBackground

    /// Карточка задачи в списке (владелец 20.11.2026): в тёмной теме заметно темнее
    /// обычной карточки `tfCard` (#101010 — тон `tfFieldDark`); светлая — как была.
    static var tfTaskListCard: Color { tfGroupedCard }

    /// Ink-цвет чипа сетки часов (Today/Upcoming) — тёмный текст поверх
    /// цветной плашки, был заведён отдельно в двух местах под разными
    /// именами (`todayChipInk`, `UpcomingHoursView`) с одним и тем же hex.
    static let tfHourChipInk = Color(hex: "#141414")

    // MARK: Служебные — вне токенов темы, не переключаются намеренно (системные/брендовые)

    /// Свайп-действие строки задачи «Изменить» — буквальный iOS-цвет жеста.
    static let tfSwipeEdit = Color(hex: "#007AFF")
    /// Свайп-действие строки задачи «Удалить» — буквальный iOS-цвет жеста.
    static let tfSwipeDelete = Color(hex: "#FF3B30")
}

/// Приоритеты: прежние оттенки в тёмной теме, читаемые акценты в светлой.
public enum TaskPriority: Int, CaseIterable, Sendable {
    case urgent = 1 // P1 «Срочный»
    case high = 2 // P2 «Высокий»
    case medium = 3 // P3 «Средний»
    case low = 4 // P4 «Низкий»

    public var color: Color {
        switch self {
        case .urgent: .tfRed
        case .high: .tfOrange
        case .medium: .tfBlue
        case .low: .tfSub
        }
    }

    public var label: String {
        switch self {
        case .urgent: "Срочный"
        case .high: "Высокий"
        case .medium: "Средний"
        case .low: "Низкий"
        }
    }
}

/// 02.09.2026, аудит DESIGN.md: заглушка «нет цвета» — проект/метка/аватар,
/// которым сервер не прислал свой цвет. Строкой (не `Color`), потому что
/// большинство мест парсят её ВМЕСТЕ с реальным цветом через один и тот же
/// `Color(hex: someOptionalString ?? TFHexDefault.unassigned)` — было
/// захардкожено `"#A6A6A6"` по отдельности штук 25 раз в разных экранах.
public enum TFHexDefault {
    public static let unassigned = "#A6A6A6"
}

// MARK: - Hex → UIColor/Color

extension UIColor {
    /// Парсер `#RRGGBB` — единственный способ завести цвет в проекте (спека: hex-литералы только тут, не в разметке экранов).
    convenience init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var rgb: UInt64 = 0
        Scanner(string: s).scanHexInt64(&rgb)
        if s.count < 6 {
            s = String(repeating: "0", count: 6 - s.count) + s
        }
        let r = Double((rgb >> 16) & 0xFF) / 255
        let g = Double((rgb >> 8) & 0xFF) / 255
        let b = Double(rgb & 0xFF) / 255
        self.init(red: r, green: g, blue: b, alpha: 1)
    }
}

public extension Color {
    /// Тот же парсер для мест, где нужен именно `Color`, а не `UIColor` (акценты без dark/light-варианта).
    init(hex: String) {
        self.init(uiColor: UIColor(hex: hex))
    }

    /// Обратный путь `Color → "#RRGGBB"` — просьба владельца 03.09.2026:
    /// «RGB-шкала, чтобы сам выбирал оттенки» у меток — нативный `ColorPicker`
    /// отдаёт `Color`, а модель хранит цвет hex-строкой, нужен мост обратно.
    func toHex() -> String {
        let resolved = resolve(in: EnvironmentValues())
        let r = Int((resolved.red * 255).rounded())
        let g = Int((resolved.green * 255).rounded())
        let b = Int((resolved.blue * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
