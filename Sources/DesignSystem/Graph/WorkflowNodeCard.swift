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
    /// Узел редактора: 240×120, детали и инструмент живут в шторке.
    static let editorSize = CGSize(width: nodeWidth, height: 120)
    /// Общий диапазон масштаба обеих поверхностей.
    static let zoom: ClosedRange<CGFloat> = 0.3 ... 2.0
    static let zoomStep: CGFloat = 1.18
    static let gridStep: CGFloat = 18
}

/// Узел графа в одном виде на три поверхности.
///
/// `compact` — полотно запуска: глиф, название и мета-строка со статусом.
/// `editor` — редактор схемы: тот же глиф и название, ниже отдельная строка
/// состояния; детали и инструмент показываются только если их передали
/// (в редакторе они уходят в шторку инспектора).
///
/// Статус показывается точкой, подписью и значком поверх глифа, а цвет глифа
/// остаётся нейтральным: вид узла и его состояние не смешиваются.
struct WorkflowNodeCard: View {
    enum Mode {
        case compact
        case editor
    }

    let title: String
    let kind: FactoryNodeKind?
    let status: String
    var mode: Mode = .compact
    /// Подробности конфига — только там, где им есть место (не в редакторе).
    var detail: String? = nil
    /// Плашка инструмента моноширинным — тоже только по месту.
    var tool: String? = nil
    var selected: Bool = false
    var size: CGSize? = nil

    private var style: WorkflowStatusStyle { WorkflowStatusStyle(status) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, TFSpacing.md)
                .padding(.top, 10)
                .padding(.bottom, mode == .editor ? 8 : 0)
            if mode == .editor {
                Rectangle()
                    .fill(Color.tfStroke.opacity(0.55))
                    .frame(height: 1)
                editorBody
            }
            Spacer(minLength: 0)
        }
        .frame(width: size?.width, height: size?.height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: TFGraph.nodeRadius, style: .continuous)
                .fill(Color.tfCard)
        }
        .overlay {
            RoundedRectangle(cornerRadius: TFGraph.nodeRadius, style: .continuous)
                .strokeBorder(nodeBorder, lineWidth: style.isRunning ? 1.5 : 1)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: TFGraph.nodeRadius + 4, style: .continuous)
                    .strokeBorder(Color.tfText.opacity(0.75), lineWidth: 2)
                    .padding(-4)
            }
        }
        .shadow(color: shadowColor, radius: style.isRunning ? 12 : 8, x: 0, y: 3)
        .opacity(style.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.accessibilityLabel(title: title, kind: kind))
    }

    private var nodeBorder: Color {
        if style.isRunning { return style.tint.opacity(0.85) }
        return Color.tfDim.opacity(0.24)
    }

    private var shadowColor: Color {
        style.isRunning ? style.tint.opacity(0.25) : Color.black.opacity(0.30)
    }

    private var header: some View {
        HStack(spacing: TFSpacing.sm) {
            glyph
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .tfText(.body)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.tfText)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    statusDot
                    Text(style.meta(kind: kind))
                        .tfText(.caption)
                        .foregroundStyle(style.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var glyph: some View {
        Image(systemName: kind?.symbol ?? "gearshape.fill")
            .tfTypeFont(size: 16, weight: .semibold)
            .foregroundStyle(Color.tfSub)
            .frame(width: TFGraph.glyph, height: TFGraph.glyph)
            .background(Color.tfText.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: TFGraph.glyphRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: TFGraph.glyphRadius, style: .continuous)
                    .strokeBorder(Color.tfStroke.opacity(0.6), lineWidth: 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if let badge = style.badge {
                    Image(systemName: badge)
                        .tfTypeFont(size: 8, weight: .bold)
                        .foregroundStyle(Color.tfPaper)
                        .frame(width: 16, height: 16)
                        .background(style.tint, in: Circle())
                        .offset(x: 4, y: 4)
                }
            }
            .accessibilityHidden(true)
    }

    private var statusDot: some View {
        Group {
            switch style.dot {
            case .filled:
                Circle().fill(style.tint)
            case .empty:
                Circle().strokeBorder(style.tint, lineWidth: 1)
            }
        }
        .frame(width: 6, height: 6)
    }

    private var editorBody: some View {
        VStack(alignment: .leading, spacing: TFSpacing.xs) {
            HStack(spacing: 5) {
                statusDot
                Text(style.label)
                    .tfText(.meta)
                    .foregroundStyle(style.tint)
                    .lineLimit(1)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .tfText(.meta)
                    .foregroundStyle(Color.tfSub)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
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
        .padding(.horizontal, TFSpacing.md)
        .padding(.vertical, TFSpacing.sm)
    }
}
