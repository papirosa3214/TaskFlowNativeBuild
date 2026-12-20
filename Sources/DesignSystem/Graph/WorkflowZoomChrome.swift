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
            if !title.isEmpty {
                Text(title)
                    .tfText(.caption)
                    .fontWeight(prominent ? .semibold : .regular)
                    .lineLimit(1)
            }
        }
        .foregroundStyle(enabled ? (tint ?? Color.tfText) : Color.tfSub)
        .padding(.horizontal, TFSpacing.sm)
        .frame(minWidth: minHeight, minHeight: minHeight)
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

/// Один хром масштаба на все поверхности: сгруппированный блок.
///
/// Стиль утверждён владельцем по нижнему блоку полотна запуска (20.12.2026):
/// одна сгруппированная плашка на тёмной подложке, без серой заливки и без
/// `.ultraThinMaterial`, который на разных фонах выглядит по-разному.
/// Блок вертикальный (`axis: .vertical`) и живёт сбоку полотна, а не снизу:
/// так он не спорит с нижними панелями и шторками. В превью карточки (260 pt)
/// он горизонтальный.
///
/// Здесь только безопасные действия над видом: масштаб и, в редакторе,
/// пауза движения связей. Запуск процесса живёт отдельной плашкой
/// (`WorkflowRunControl`): одна иконка — одно действие.
struct WorkflowZoomChrome: View {
    let zoom: CGFloat
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    var onToggleMotion: (() -> Void)? = nil
    var motionPaused: Bool = false
    /// Вертикальный блок (по умолчанию) или горизонтальный — для мест,
    /// где хром стоит строкой.
    var axis: Axis = .vertical

    /// Кнопка остаётся не меньше 44 pt и растёт вместе с текстом, но с
    /// потолком: блок живёт поверх полотна фиксированной высоты (260 pt
    /// в превью карточки), и при максимальном размере шрифта без потолка
    /// он вылезал бы за край.
    @ScaledMetric(relativeTo: .caption) private var scaledSide: CGFloat = TFGraph.hitTarget
    /// Глиф кнопки растёт вместе с Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var scaledGlyph: CGFloat = 16
    private var side: CGFloat { min(scaledSide, 48) }
    private var glyph: CGFloat { min(scaledGlyph, 22) }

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
                    .keyboardShortcut("-", modifiers: .command)
                Text(percentText)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: side, minHeight: isVertical ? TFSpacing.xl : side)
                    .accessibilityLabel("Масштаб")
                    .accessibilityValue(percentText)
                    .accessibilityHint("Смахните вверх или вниз, чтобы изменить масштаб")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: onZoomIn()
                        case .decrement: onZoomOut()
                        @unknown default: break
                        }
                    }
                button(symbol: "plus", label: "Увеличить", identifier: "canvas.zoomIn", action: onZoomIn)
                    .keyboardShortcut("=", modifiers: .command)
                WorkflowChromeDivider(axis: axis)
                button(symbol: "viewfinder", label: "По размеру", identifier: "canvas.fit", action: onFit)
                    .keyboardShortcut("0", modifiers: .command)
                if let onToggleMotion {
                    WorkflowChromeDivider(axis: axis)
                    // Один значок на оба состояния и никакого play.fill:
                    // play.fill значит только «запустить процесс».
                    button(symbol: "playpause.fill",
                           label: motionPaused ? "Продолжить движение" : "Пауза движения",
                           identifier: "canvas.motion", action: onToggleMotion)
                        .keyboardShortcut("p", modifiers: .command)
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

/// Запуск процесса отдельной плашкой: одна кнопка, одно действие.
/// Запуск доступен: владелец, есть шаблон, процесс не идёт.
/// `play.fill` всегда запускает, `stop.fill` всегда останавливает;
/// у не-владельца плашки нет вовсе — её просто не передают.
/// Оба действия спрашивают подтверждение: запуск тратит токены.
struct WorkflowRunControl: View {
    let runActive: Bool
    var canStart: Bool = true
    let onStart: () -> Void
    let onStop: () -> Void

    /// Та же кнопка 44 pt с потолком роста, что и у хрома масштаба.
    @ScaledMetric(relativeTo: .caption) private var scaledSide: CGFloat = TFGraph.hitTarget
    @ScaledMetric(relativeTo: .body) private var scaledGlyph: CGFloat = 16
    @State private var confirming = false
    /// Намерение на момент тапа. Живой `runActive` может измениться, пока
    /// открыт диалог, и тогда «Остановить» подменилось бы на «Запустить».
    @State private var confirmingStop = false

    private var side: CGFloat { min(scaledSide, 48) }
    private var glyph: CGFloat { min(scaledGlyph, 22) }
    private var enabled: Bool { runActive || canStart }

    var body: some View {
        WorkflowChromeGroup {
            Button {
                confirmingStop = runActive
                confirming = true
            } label: {
                Image(systemName: runActive ? "stop.fill" : "play.fill")
                    .tfTypeFont(size: glyph, weight: .medium)
                    .foregroundStyle(enabled ? (runActive ? Color.tfRed : Color.tfGreen) : Color.tfSub)
                    .frame(width: side, height: side)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .accessibilityLabel(runActive ? "Остановить процесс" : "Запустить процесс")
            .accessibilityIdentifier("canvas.run")
        }
        .fixedSize()
        .confirmationDialog(
            confirmingStop ? "Остановить процесс?" : "Запустить процесс?",
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            if confirmingStop {
                Button("Остановить", role: .destructive, action: onStop)
            } else {
                Button("Запустить", action: onStart)
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text(confirmingStop ? "Текущий процесс остановится." : "Это потратит токены.")
        }
    }
}

/// Одна панель действий графа на всех поверхностях (полотно запуска,
/// конструктор, шапка карточки): [«Добавить этап» | разделитель | «⋯» меню].
///
/// В меню один и тот же набор: «Импорт схемы», «Создать пустой граф»,
/// «Связи (N)», «Экспорт схемы». Недоступный пункт не показывается вовсе
/// (правило владельца в DESIGN.md), серым он бывает только на время запроса.
struct WorkflowChromeBar: View {
    var identifierPrefix: String = "graph"
    var addTitle: String = "Добавить этап"
    var addEnabled: Bool = true
    let onAdd: () -> Void

    /// Запрос уже идёт: пункты гаснут, чтобы двойной тап не создал два шаблона.
    var importEnabled: Bool = true
    var onImport: (() -> Void)? = nil
    var blankEnabled: Bool = true
    var onBlank: (() -> Void)? = nil
    var edgesCount: Int = 0
    var onEdges: (() -> Void)? = nil
    /// Готовый JSON шаблона для «Экспорт схемы»; nil — пункт скрыт.
    var exportText: String? = nil
    var exportName: String = "Рабочий процесс"

    private var hasMenu: Bool {
        onImport != nil || onBlank != nil || onEdges != nil || exportText != nil
    }

    var body: some View {
        WorkflowChromeGroup {
            HStack(spacing: 0) {
                WorkflowChromeSegment(
                    title: addTitle,
                    identifier: "\(identifierPrefix).add",
                    enabled: addEnabled,
                    prominent: true,
                    action: onAdd
                )
                if hasMenu {
                    WorkflowChromeDivider(axis: .horizontal)
                    Menu {
                        menuContent
                    } label: {
                        WorkflowChromeSegmentLabel(title: "", symbol: "ellipsis")
                    }
                    .accessibilityLabel("Ещё действия с графом")
                    .accessibilityIdentifier("\(identifierPrefix).more")
                }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private var menuContent: some View {
        if let onImport {
            Button(action: onImport) {
                Label("Импорт схемы", systemImage: "square.and.arrow.down")
            }
            .disabled(!importEnabled)
            .accessibilityLabel("Импорт схемы")
            .accessibilityIdentifier("\(identifierPrefix).import")
        }
        if let onBlank {
            Button(action: onBlank) {
                Label("Создать пустой граф", systemImage: "rectangle.dashed")
            }
            .disabled(!blankEnabled)
            .accessibilityLabel("Создать пустой граф")
            .accessibilityIdentifier("\(identifierPrefix).blank")
        }
        if let onEdges {
            Button(action: onEdges) {
                Label("Связи (\(edgesCount))", systemImage: "arrow.triangle.branch")
            }
            .accessibilityLabel("Связи, \(edgesCount)")
            .accessibilityIdentifier("\(identifierPrefix).edges")
        }
        if let exportText {
            ShareLink(item: exportText, preview: SharePreview(exportName)) {
                Label("Экспорт схемы", systemImage: "square.and.arrow.up")
            }
            .accessibilityLabel("Экспорт схемы")
            .accessibilityIdentifier("\(identifierPrefix).export")
        }
    }
}

/// Селектор шаблона отдельной группой над полотном. На время запуска
/// выключен и показывает имя запущенного шаблона, а не выбранного.
struct WorkflowTemplatePicker: View {
    let name: String
    let templates: [ApiFactoryTemplateSummary]
    var enabled: Bool = true
    var identifier: String = "graph.template"
    let onChoose: (String) -> Void

    var body: some View {
        WorkflowChromeGroup {
            Menu {
                ForEach(templates) { template in
                    Button("\(template.name) · v\(template.version)") {
                        onChoose(template.slug)
                    }
                }
            } label: {
                HStack(spacing: TFSpacing.xs) {
                    Text(name)
                        .tfText(.caption)
                        .foregroundStyle(enabled ? Color.tfText : Color.tfSub)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .tfTypeFont(size: 10, weight: .regular)
                        .foregroundStyle(Color.tfSub)
                }
                .padding(.horizontal, TFSpacing.sm)
                .frame(minHeight: TFHitTarget.min)
                .contentShape(Rectangle())
            }
            .disabled(!enabled)
            .accessibilityLabel("Шаблон: \(name)")
            .accessibilityHint(enabled ? "Выберите шаблон" : "Недоступно во время запуска")
            .accessibilityIdentifier(identifier)
        }
        .fixedSize()
    }
}
