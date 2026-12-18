import SwiftUI

/// Поля ввода — spec/DESIGN-TOKENS.md §4 «Поля ввода» + §2 (16px обязателен
/// для текста внутри поля — единственное место, где эта ступень шкалы легальна).
public enum TFFieldSurface {
    /// Обычное поле на карточке (`tfFieldOnCard`).
    case card
    /// Почти чёрное поле с тонкой тёмно-красной кромкой — форма рутины.
    case dark
    /// Плитка без рамки — поле внутри карточки чата (`tfTile`).
    case tile
    /// Стеклянное поле пилюли композера (17.12.2026): материал, светлая
    /// обводка и блик — поле лежит НА стекле панели, а не под ним.
    case glass
}

public struct TFTextField: View {
    let placeholder: String
    @Binding var text: String
    let icon: String?
    let surface: TFFieldSurface

    /// 14.09.2026, Dynamic Type: высота поля растёт с текстом (было жёсткое
    /// `.frame(height: 52)` — крупный ввод обрезался). `minHeight` сохраняет
    /// базовый ритм 52 и даёт полю вырасти при необходимости.
    @ScaledMetric(relativeTo: .callout) private var minHeight: CGFloat = TFField.height
    /// Иконка слева — вместе с текстом, иначе на крупном кегле она теряется
    /// на фоне выросшей строки.
    @ScaledMetric(relativeTo: .callout) private var iconSize: CGFloat = TFIconSize.sm

    public init(_ placeholder: String, text: Binding<String>, icon: String? = nil,
                surface: TFFieldSurface = .card) {
        self.placeholder = placeholder
        _text = text
        self.icon = icon
        self.surface = surface
    }

    public var body: some View {
        HStack(spacing: TFField.iconTextGap) {
            if let icon {
                Image(systemName: icon)
                    .tfTypeFont(size: iconSize)
                    .foregroundStyle(Color.tfDim)
            }
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Color.tfDim))
                .tfText(.input)
                .foregroundStyle(Color.tfText)
        }
        .padding(.horizontal, TFSpacing.lg)
        .frame(minHeight: minHeight)
        .background {
            if surface == .glass {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.02)],
                                       startPoint: .top, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
                    }
            } else {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .fill(surface == .dark ? Color.tfFieldDark : surface == .tile ? Color.tfTile : Color.tfFieldOnCard)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: TFRadius.lg))
        .overlay {
            if surface == .glass {
                RoundedRectangle(cornerRadius: TFRadius.lg)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            } else if surface == .dark {
                RoundedRectangle(cornerRadius: TFRadius.lg)
                    .stroke(Color.tfFieldBorder, lineWidth: 1)
            }
        }
    }
}

/// Строка внутри `FieldGroup` — «Срок и время», «Проект», «Приоритет», «Метки»
/// (task-new.png): иконка слева, заголовок, значение справа + шеврон, тап
/// целиком открывает выбор. Разделитель между строками рисует контейнер `TFFieldGroup`.
public struct TFFieldRow: View {
    let icon: String
    let title: String
    let value: String
    /// Цвет значения — обычно `sub`, но «Приоритет: Срочный» красится акцентом.
    let valueColor: Color
    let action: () -> Void

    /// 14.09.2026, Dynamic Type: базовый ритм строки и иконка растут вместе
    /// с текстом. `minHeight` (а не `height`) здесь стоял и раньше — обрезки
    /// не было, добавлено ради сохранения пропорции строки на крупном кегле.
    @ScaledMetric(relativeTo: .subheadline) private var minHeight: CGFloat = TFField.height
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = TFIconSize.sm

    public init(icon: String, title: String, value: String, valueColor: Color = .tfSub, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.value = value
        self.valueColor = valueColor
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: TFField.iconTextGap) {
                Image(systemName: icon)
                    .tfTypeFont(size: iconSize)
                    .foregroundStyle(Color.tfDim)
                    .frame(width: iconSize)
                Text(title)
                    .tfText(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.tfText)
                Spacer()
                Text(value)
                    .tfText(.body)
                    .foregroundStyle(valueColor)
                Image(systemName: "chevron.right")
                    .tfTypeFont(size: 13)
                    .foregroundStyle(Color.tfDim)
            }
            .padding(.horizontal, TFField.cardInsetH)
            .frame(minHeight: minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(TFTapRowStyle())
    }
}

/// Карточка-контейнер для группы `TFFieldRow` — фон `card`, радиус 16px,
/// разделители 1px `stroke` между строками (не во всю ширину карточки — инсет `mx-4`).
public struct TFFieldGroup<Content: View>: View {
    let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        // Как карточки «Настроек»: тёмная подложка и тонкая тёмно-красная
        // рамка (владелец 06.11.2026: «верхнюю почему-то забил»).
        TFCard(padding: 0, bordered: true) {
            VStack(spacing: 0) {
                content
            }
        }
    }
}

/// Разделитель между строками `TFFieldGroup` — вставляется вручную между
/// строками контента (SwiftUI не даёт «разделитель кроме первого» декларативно
/// проще, чем явной расстановкой).
public struct TFFieldDivider: View {
    public init() {}
    public var body: some View {
        Rectangle()
            .fill(Color.tfStroke)
            .frame(height: TFBorder.width)
            .padding(.horizontal, TFField.cardInsetH)
    }
}

#Preview("Поля ввода") {
    VStack(spacing: TFSpacing.lg) {
        TFTextField("Название задачи", text: .constant(""))
        TFFieldGroup {
            TFFieldRow(icon: "calendar", title: "Срок и время", value: "Не установлен") {}
            TFFieldDivider()
            TFFieldRow(icon: "number", title: "Проект", value: "AI Control Center") {}
            TFFieldDivider()
            TFFieldRow(icon: "flag", title: "Приоритет", value: "Срочный", valueColor: .tfRed) {}
            TFFieldDivider()
            TFFieldRow(icon: "tag", title: "Метки", value: "Нет") {}
        }
    }
    .padding()
    .background(Color.tfBackground)
}
