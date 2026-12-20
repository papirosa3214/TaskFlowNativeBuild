import SwiftUI

/// Сгруппированный блок управления графом: одна тёмная плашка со скруглением,
/// тонкой обводкой и мягкой тенью. Стиль утверждён владельцем 20.12.2026 по
/// нижнему блоку запуска: не серая заливка, не материал, а единый тёмный блок,
/// внутри которого сегменты разделены только линией.
struct WorkflowChromeGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(Color.tfBackground,
                        in: RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: TFRadius.lg, style: .continuous)
                    .strokeBorder(Color.tfStroke, lineWidth: 1)
            }
            .tfShadow(TFShadow.dropdown)
    }
}

/// Тонкий разделитель между сегментами группы. `axis` — ось самой группы:
/// в вертикальном блоке линия горизонтальная, в горизонтальном — вертикальная.
struct WorkflowChromeDivider: View {
    var axis: Axis = .vertical
    var length: CGFloat = 18

    private var isVertical: Bool {
        switch axis {
        case .vertical: true
        case .horizontal: false
        }
    }

    var body: some View {
        Rectangle()
            .fill(Color.tfStroke)
            .frame(width: isVertical ? length : 1,
                   height: isVertical ? 1 : length)
            .accessibilityHidden(true)
    }
}

/// Подпись сегмента сгруппированного блока: одна высота 44 pt и один вид
/// у кнопок, меню и ShareLink. Отдельных «пилюль» в хроме больше нет.
struct WorkflowChromeSegmentLabel: View {
    let title: String
    var symbol: String? = nil
    var enabled: Bool = true
    var prominent: Bool = false
    var tint: Color? = nil

    /// Тап-зона сегмента не меньше 44 pt и растёт вместе с текстом.
    @ScaledMetric(relativeTo: .caption) private var minHeight: CGFloat = TFHitTarget.min

    var body: some View {
        HStack(spacing: TFSpacing.xs) {
            if let symbol {
                Image(systemName: symbol)
                    .tfTypeFont(size: 13, weight: .semibold)
            }
            Text(title)
                .tfText(.caption)
                .fontWeight(prominent ? .semibold : .regular)
                .lineLimit(1)
        }
        .foregroundStyle(enabled ? (tint ?? Color.tfText) : Color.tfSub)
        .padding(.horizontal, TFSpacing.sm)
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }
}

/// Текстовый сегмент сгруппированного блока: та же высота 44 pt и тот же фон
/// группы, что у кнопок масштаба. Отдельных «пилюль» в хроме больше нет.
struct WorkflowChromeSegment: View {
    let title: String
    var symbol: String? = nil
    var identifier: String? = nil
    var enabled: Bool = true
    var prominent: Bool = false
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            WorkflowChromeSegmentLabel(title: title, symbol: symbol,
                                       enabled: enabled, prominent: prominent, tint: tint)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// Один хром управления на все поверхности: сгруппированный блок.
///
/// Стиль утверждён владельцем по нижнему блоку полотна запуска (20.12.2026):
/// одна сгруппированная плашка на тёмной подложке, без серой заливки и без
/// `.ultraThinMaterial`, который на разных фонах выглядит по-разному.
/// Блок вертикальный (`axis: .vertical`) и живёт сбоку полотна, а не снизу:
/// так он не спорит с нижними панелями и шторками.
/// Запуск процесса — ровно одна кнопка play/stop здесь же, без дублей
/// отдельными пилюлями под полотном.
struct WorkflowZoomChrome: View {
    let zoom: CGFloat
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    var onToggleMotion: (() -> Void)? = nil
    var motionPaused: Bool = false
    /// Запуск активен: кнопка показывает «стоп» и останавливает процесс.
    var runActive: Bool = false
    /// Запуск доступен: владелец, есть шаблон, процесс не идёт.
    var canStartRun: Bool = false
    /// Одна кнопка play/stop. Когда она есть, пауза движения не показывается,
    /// чтобы в блоке не было двух похожих иконок.
    var onToggleRun: (() -> Void)? = nil
    /// Вертикальный блок (по умолчанию) или горизонтальный — для мест,
    /// где хром стоит строкой.
    var axis: Axis = .vertical

    /// Кнопка остаётся не меньше 44 pt и растёт вместе с текстом.
    @ScaledMetric(relativeTo: .caption) private var side: CGFloat = TFGraph.hitTarget
    /// Глиф кнопки растёт вместе с Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 16

    private var isVertical: Bool {
        switch axis {
        case .vertical: true
        case .horizontal: false
        }
    }

    private var percentText: String {
        "\(Int((zoom * 100).rounded()))%"
    }

    private var layout: AnyLayout {
        isVertical
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(spacing: 0))
    }

    var body: some View {
        WorkflowChromeGroup {
            layout {
                button(symbol: "minus", label: "Уменьшить", identifier: "canvas.zoomOut", action: onZoomOut)
                Text(percentText)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: side, minHeight: isVertical ? TFSpacing.xl : side)
                    .accessibilityLabel("Масштаб \(percentText)")
                button(symbol: "plus", label: "Увеличить", identifier: "canvas.zoomIn", action: onZoomIn)
                WorkflowChromeDivider(axis: axis)
                button(symbol: "viewfinder", label: "По размеру", identifier: "canvas.fit", action: onFit)
                if let onToggleRun {
                    WorkflowChromeDivider(axis: axis)
                    button(symbol: runActive ? "stop.fill" : "play.fill",
                           label: runActive ? "Остановить процесс" : "Запустить процесс",
                           identifier: "canvas.run",
                           tint: runActive ? Color.tfRed : Color.tfGreen,
                           enabled: runActive || canStartRun,
                           action: onToggleRun)
                } else if let onToggleMotion {
                    WorkflowChromeDivider(axis: axis)
                    button(symbol: motionPaused ? "play.fill" : "pause.fill",
                           label: motionPaused ? "Продолжить движение" : "Пауза движения",
                           identifier: "canvas.motion", action: onToggleMotion)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Управление полотном")
    }

    private func button(symbol: String, label: String, identifier: String,
                        tint: Color = Color.tfText, enabled: Bool = true,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .tfTypeFont(size: glyph, weight: .medium)
                .foregroundStyle(enabled ? tint : Color.tfSub)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
