import SwiftUI

/// Размеры графа рабочего процесса — один набор на все три поверхности.
/// Ширина узла общая для запуска и редактора, отличается только высота:
/// у редактора в узле живёт вторая строка статуса.
enum TFGraph {
    static let nodeWidth: CGFloat = 240
    static let nodeRadius: CGFloat = 14
    static let nodeRadiusGroup: CGFloat = 20
    static let glyph: CGFloat = 36
    static let glyphRadius: CGFloat = 10
    static let portDot: CGFloat = 12
    static let hitTarget: CGFloat = TFHitTarget.min
    static let edgeWidth: CGFloat = 1.5
    static let edgeWidthActive: CGFloat = 2.5
    /// Компактный узел полотна запуска.
    static let compactSize = CGSize(width: nodeWidth, height: 84)
    /// Узел редактора: 240×120, длинные детали и инструмент живут в шторке.
    static let editorSize = CGSize(width: nodeWidth, height: 120)
    /// Общий диапазон масштаба обеих поверхностей.
    static let zoom: ClosedRange<CGFloat> = 0.3 ... 2.0
    static let zoomStep: CGFloat = 1.18
    static let gridStep: CGFloat = 18
}

/// Узел графа в одном виде на три поверхности.
///
/// Анатомия одна и та же в обоих режимах:
///   • слева глиф вида в акценте вида;
///   • справа название (до двух строк) и строка вида;
///   • снизу статус точкой и подписью, справа плашка инструмента;
///   • в редакторе между шапкой и статусом разделитель и строка деталей.
///
/// Вид и состояние не смешиваются: акцент на глифе и подписи вида отвечает
/// за «что это за этап», а точка, кольцо, подпись статуса и значок поверх
/// глифа — за «как он себя чувствует». Поэтому узлы различимы на «по размеру»
/// (по цвету глифа), а running/blocked/failed читаются отдельно.
struct WorkflowNodeCard: View {
    enum Mode {
        case compact
        case editor
    }

    let title: String
    let kind: FactoryNodeKind?
    let status: String
    var mode: Mode = .compact
    /// Подробности конфига: одна-две строки под статусом.
    var detail: String? = nil
    /// Плашка инструмента моноширинным.
    var tool: String? = nil
    var selected: Bool = false
    var size: CGSize? = nil

    @ScaledMetric(relativeTo: .body) private var glyphSize: CGFloat = TFGraph.glyph
    @ScaledMetric(relativeTo: .body) private var dotSize: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var style: WorkflowStatusStyle { WorkflowStatusStyle(status) }
    private var accent: Color { WorkflowStatusStyle.kindAccent(kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, TFSpacing.md)
                .padding(.top, 10)
            if mode == .editor {
                Rectangle()
                    .fill(Color.tfStroke.opacity(0.55))
                    .frame(height: 1)
                    .padding(.top, TFSpacing.sm)
                editorBody
                    .padding(.horizontal, TFSpacing.md)
                    .padding(.top, TFSpacing.sm)
                Spacer(minLength: 0)
            } else {
                // Минимум 2 pt, а не воздух: при названии в две строки узел
                // укладывается в 84 pt без обрезки, при одной — воздух
                // забирает Spacer и статус остаётся у нижнего края.
                Spacer(minLength: 2)
                compactFooter
                    .padding(.horizontal, TFSpacing.md)
            }
        }
        .padding(.bottom, TFSpacing.sm)
        .frame(width: size?.width, height: size?.height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: TFGraph.nodeRadius, style: .continuous)
                .fill(Color.tfCard)
                .overlay {
                    if style.isFailed || style.needsOwner {
                        RoundedRectangle(cornerRadius: TFGraph.nodeRadius, style: .continuous)
                            .fill(style.tint.opacity(0.06))
                    }
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: TFGraph.nodeRadius, style: .continuous)
                .strokeBorder(nodeBorder, lineWidth: borderWidth)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: TFGraph.nodeRadius + 4, style: .continuous)
                    .strokeBorder(Color.tfText.opacity(0.75), lineWidth: 2)
                    .padding(-4)
            }
        }
        .shadow(color: shadowColor, radius: shadowRadius, x: 0, y: 3)
        .opacity(style.opacity)
        .animation(TFMotion.animation(TFMotion.tap, reduceMotion: reduceMotion), value: status)
        .animation(TFMotion.animation(TFMotion.tap, reduceMotion: reduceMotion), value: selected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.accessibilityLabel(title: title, kind: kind))
    }

    // MARK: - Шапка

    private var header: some View {
        HStack(alignment: .top, spacing: TFSpacing.sm) {
            glyph
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .tfText(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                if mode != .editor || kind != .condition {
                    Text(kind?.title ?? "Этап")
                        .tfText(.caption)
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var glyph: some View {
        ZStack {
            // Силуэт вида: на «по размеру» подписи уже не читаются, а форма
            // глифа остаётся. Поэтому вид различается не только оттенком
            // (у паузы и текста акценты нейтральные, у тёплых видов близкие),
            // но и очертанием: круг, капсула, ромб, шестиугольник, квадрат.
            KindGlyphShape(kind: kind)
                .fill(accent.opacity(0.14))
            KindGlyphShape(kind: kind)
                .stroke(accent.opacity(0.38),
                        style: StrokeStyle(lineWidth: 1, dash: kindGlyphDashed ? [3, 2] : []))
            Image(systemName: kind?.symbol ?? "gearshape.fill")
                .tfTypeFont(size: 16, weight: .semibold)
                .foregroundStyle(accent)
        }
        .frame(width: glyphSize, height: glyphSize)
        .overlay(alignment: .bottomTrailing) {
            if let badge = style.badge {
                Image(systemName: badge)
                    .tfTypeFont(size: 8, weight: .bold)
                    .foregroundStyle(Color.tfPaper)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(style.tint, in: Circle())
                    .offset(x: 4, y: 4)
            }
        }
        .accessibilityHidden(true)
    }

    /// Пунктирная обводка добавляет второе различие там, где силуэт общий:
    /// текст и контекст, пауза и навык, слияние и триггер.
    private var kindGlyphDashed: Bool {
        switch kind {
        case .text, .wait, .loop: true
        default: false
        }
    }

    // MARK: - Статус

    private var statusDot: some View {
        Group {
            switch style.dot {
            case .filled:
                Circle().fill(style.tint)
            case .empty:
                Circle().strokeBorder(style.tint, lineWidth: 1)
            }
        }
        .frame(width: dotSize, height: dotSize)
        .shadow(color: style.isRunning ? style.tint.opacity(0.6) : .clear,
                radius: style.isRunning ? 3 : 0)
        .accessibilityHidden(true)
    }

    private var compactFooter: some View {
        HStack(spacing: 5) {
            statusDot
            Text(style.label)
                .tfText(.caption)
                .foregroundStyle(style.tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            toolChip
        }
    }

    private var editorBody: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(spacing: 5) {
                statusDot
                Text(style.label)
                    .tfText(.meta)
                    .foregroundStyle(style.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                toolChip
            }
            if let detail, !detail.isEmpty {
                // Одна строка: узел редактора 120 pt, и вторая строка деталей
                // уже выталкивала бы статус. Полный текст — в шторке.
                Text(detail)
                    .tfText(.caption)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    @ViewBuilder
    private var toolChip: some View {
        if let tool, !tool.isEmpty {
            Text(tool)
                .textCase(.uppercase)
                .tfText(.caption)
                .monospaced()
                .foregroundStyle(Color.tfSub)
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.tfStroke.opacity(0.7), lineWidth: 1)
                }
        }
    }

    // MARK: - Рамка

    private var nodeBorder: Color {
        if selected { return Color.tfText.opacity(0.55) }
        if style.isRunning { return style.tint.opacity(0.9) }
        if style.isFailed || style.needsOwner { return style.tint.opacity(0.6) }
        return Color.tfDim.opacity(0.24)
    }

    private var borderWidth: CGFloat {
        selected || style.isRunning || style.isFailed || style.needsOwner ? 1.5 : 1
    }

    private var shadowColor: Color {
        if style.isRunning { return style.tint.opacity(0.25) }
        if style.isFailed || style.needsOwner { return style.tint.opacity(0.12) }
        return Color.black.opacity(0.30)
    }

    private var shadowRadius: CGFloat {
        style.isRunning ? 12 : 8
    }
}

/// Силуэт глифа вида узла: форма читается даже на «по размеру» (30%), когда
/// подписи и иконки внутри уже не разобрать. Цвет вида остаётся в палитре,
/// форма — второе, независимое от цвета различие.
private struct KindGlyphShape: Shape {
    let kind: FactoryNodeKind?

    func path(in rect: CGRect) -> Path {
        switch kind {
        case .trigger, .loop:
            // Стадион: капсула во всю ширину, но ниже — при квадратной рамке
            // обычная капсула стала бы просто кругом.
            let inner = CGRect(x: rect.minX, y: rect.minY + rect.height * 0.12,
                               width: rect.width, height: rect.height * 0.76)
            return Capsule().path(in: inner)
        case .skill, .wait:
            return Circle().path(in: rect)
        case .condition:
            return polygon([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY),
                            CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)])
        case .worker:
            return hexagon(in: rect)
        case .merge:
            // Воронка: две ветки сверху сходятся в одну точку снизу.
            return polygon([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                            CGPoint(x: rect.midX, y: rect.maxY)])
        case .script:
            return RoundedRectangle(cornerRadius: 2, style: .continuous).path(in: rect)
        case .attachment:
            return RoundedRectangle(cornerRadius: 6, style: .continuous).path(in: rect)
        default:
            // Контекст и текст: один силуэт, но у текста пунктирная обводка.
            return RoundedRectangle(cornerRadius: 10, style: .continuous).path(in: rect)
        }
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func hexagon(in rect: CGRect) -> Path {
        var points: [CGPoint] = []
        for index in 0..<6 {
            let angle = CGFloat(index) * .pi / 3 - .pi / 6
            points.append(CGPoint(x: rect.midX + cos(angle) * rect.width / 2,
                                  y: rect.midY + sin(angle) * rect.height / 2))
        }
        return polygon(points)
    }
}
