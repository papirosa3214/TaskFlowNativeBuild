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
/// Здесь только безопасные действия над видом: масштаб и «по размеру».
/// Запуск процесса живёт отдельной плашкой (`WorkflowRunControl`):
/// одна иконка — одно действие, `play` ↔ квадрат стопа.
struct WorkflowZoomChrome: View {
    let zoom: CGFloat
    let onZoomOut: () -> Void
    let onZoomIn: () -> Void
    let onFit: () -> Void
    /// Вертикальный блок (по умолчанию) или горизонтальный — для мест,
    /// где хром стоит строкой.
    var axis: Axis = .vertical
    var controlScale: CGFloat = 1
    var maximumSide: CGFloat = .infinity

    /// Запуск процесса внутри того же блока, что и масштаб: одна кнопка
    /// play ↔ квадрат стопа (решение владельца 20.12.2026).
    var runActive: Bool = false
    var canStartRun: Bool = false
    var onToggleRun: (() -> Void)? = nil

    @State private var confirmingStop = false

    /// Кнопка остаётся не меньше 44 pt и растёт вместе с текстом, но с
    /// потолком: блок живёт поверх полотна фиксированной высоты (260 pt
    /// в превью карточки), и при максимальном размере шрифта без потолка
    /// он вылезал бы за край.
    @ScaledMetric(relativeTo: .caption) private var scaledSide: CGFloat = TFGraph.hitTarget
    /// Глиф кнопки растёт вместе с Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var scaledGlyph: CGFloat = 16
    private var baseSide: CGFloat { min(scaledSide, 48) }
    private var width: CGFloat { min(max(TFHitTarget.min, baseSide + (controlScale > 1 ? 4 : 0)), maximumSide) }
    private var height: CGFloat { baseSide + (controlScale > 1 ? TFGraph.gridStep : 0) }
    private var glyph: CGFloat { min(scaledGlyph, 22) * controlScale }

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
                    .tfTypeFont(size: 13 * controlScale)
                    .foregroundStyle(Color.tfSub)
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(minWidth: width, minHeight: isVertical ? TFSpacing.xl : height)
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
                // Запуск доступен: владелец, есть шаблон, процесс не идёт.
                // у не-владельца плашки нет вовсе — её просто не передают.
                if let onToggleRun {
                    WorkflowChromeDivider(axis: axis)
                    button(symbol: runActive ? "stop.fill" : "play.fill",
                           label: runActive ? "Остановить процесс" : "Запустить процесс",
                           identifier: "canvas.run",
                           tint: runActive ? Color.tfRed : Color.tfGreen,
                           enabled: runActive || canStartRun,
                           action: {
                               if runActive { confirmingStop = true }
                               else if canStartRun { onToggleRun() }
                           })
                }
            }
        }
        .confirmationDialog("Остановить процесс?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Остановить", role: .destructive) {
                if runActive { onToggleRun?() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Текущий процесс остановится.")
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
                .frame(width: width, height: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}


/// Селектор шаблона отдельной группой над полотном. На время запуска
/// выключен и показывает имя запущенного шаблона, а не выбранного.
struct WorkflowTemplatePicker: View {
    let name: String
    var enabled: Bool = true
    var identifier: String = "graph.template"
    /// Управление схемой живёт здесь, а не отдельной панелью на полотне:
    /// импорт и пустой граф создают шаблон, экспорт выгружает текущий.
    var onImport: (() -> Void)? = nil
    var onBlank: (() -> Void)? = nil
    var onCreateNode: (() -> Void)? = nil
    var canCreateNode = false
    var exportText: String? = nil
    var exportName: String = "Рабочий процесс"
    let onBrowseTemplates: () -> Void


    var body: some View {
        WorkflowChromeGroup {
            Menu {
                Button(action: onBrowseTemplates) {
                    Label("Выбрать шаблон", systemImage: "square.grid.2x2")
                }
                .accessibilityIdentifier("graph.template.browse")
                if onImport != nil || onBlank != nil || onCreateNode != nil || exportText != nil {
                    Divider()
                }
                if let onImport {
                    Button(action: onImport) {
                        Label("Импорт схемы", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("graph.import")
                }
                if let onBlank {
                    Button(action: onBlank) {
                        Label("Создать пустой граф", systemImage: "rectangle.dashed")
                    }
                    .accessibilityIdentifier("graph.blank")
                }
                if let onCreateNode {
                    Button(action: onCreateNode) {
                        Label("Создать узел", systemImage: "plus")
                    }
                    .disabled(!canCreateNode)
                    .accessibilityIdentifier("task.graph.add-node")
                }
                if let exportText {
                    ShareLink(item: exportText, preview: SharePreview(exportName)) {
                        Label("Экспорт схемы", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("graph.export")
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
/// конструктор, шапка карточки): все действия видны сегментами одного блока.
///
/// Никакого «⋯»: кнопка-загадка прячет смысл, а в этом разделе действий мало.
/// Недоступный пункт не показывается вовсе
/// (правило владельца в DESIGN.md), серым он бывает только на время запроса.

extension Array where Element == ApiFactoryTemplateSummary {
    /// Одна строка на шаблон: последняя версия. Иначе меню превращается в
    /// простыню «API-интеграция · v14 … v1» - все опубликованные версии.
    var latestBySlug: [ApiFactoryTemplateSummary] {
        var bySlug: [String: ApiFactoryTemplateSummary] = [:]
        for template in self {
            if let existing = bySlug[template.slug], existing.version >= template.version { continue }
            bySlug[template.slug] = template
        }
        return bySlug.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
