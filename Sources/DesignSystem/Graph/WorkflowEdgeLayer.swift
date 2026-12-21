import SwiftUI

/// Стиль связи графа: обычная, активная (у неё идёт этап), ошибка, выбранная.
enum WorkflowEdgeStyle: Equatable {
    case normal
    case active
    case error
    case selected

    var color: Color {
        switch self {
        case .normal: Color.tfSub.opacity(0.42)
        case .active: Color.tfBlue.opacity(0.70)
        case .error: WorkflowStatusStyle("failed").tint
        case .selected: Color.tfText.opacity(0.75)
        }
    }

    var width: CGFloat {
        switch self {
        case .normal: TFGraph.edgeWidth
        case .active, .error, .selected: TFGraph.edgeWidthActive
        }
    }
}

/// Геометрия связи: вертикальная дуга «низ → верх» на обеих поверхностях
/// (полотно запуска и редактор); горизонтальная «право → лево» оставлена для
/// цепочек, выстроенных в ряд. Одна формула на все поверхности.
enum WorkflowEdgePath {
    enum Orientation {
        case vertical
        case horizontal
    }

    static func path(from start: CGPoint, to end: CGPoint,
                     sourceSide: WorkflowPortGeometry.Side, targetSide: WorkflowPortGeometry.Side) -> Path {
        if sourceSide == .bottom, targetSide == .top, end.y >= start.y {
            return path(from: start, to: end, orientation: .vertical)
        }
        let distance = max(24, hypot(end.x - start.x, end.y - start.y) / 2)
        func control(_ point: CGPoint, side: WorkflowPortGeometry.Side) -> CGPoint {
            switch side {
            case .top: CGPoint(x: point.x, y: point.y - distance)
            case .right: CGPoint(x: point.x + distance, y: point.y)
            case .bottom: CGPoint(x: point.x, y: point.y + distance)
            case .left: CGPoint(x: point.x - distance, y: point.y)
            }
        }
        var path = Path()
        path.move(to: start)
        path.addCurve(to: end, control1: control(start, side: sourceSide),
                      control2: control(end, side: targetSide))
        return path
    }

    static func path(from start: CGPoint, to end: CGPoint, orientation: Orientation) -> Path {
        var path = Path()
        switch orientation {
        case .vertical:
            let bend = max(12, (end.y - start.y) / 2)
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: start.x, y: start.y + bend),
                          control2: CGPoint(x: end.x, y: end.y - bend))
        case .horizontal:
            let distance = end.x - start.x
            let curvature: CGFloat = 0.25
            let delta = distance >= 0 ? 0.5 * distance : curvature * 25 * sqrt(-distance)
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: start.x + delta, y: start.y),
                          control2: CGPoint(x: end.x - delta, y: end.y))
        }
        return path
    }
}

/// Слой связей: подложка, линия по стилю и медленный бегущий пунктир у
/// активных связей. Анимация отключается «Уменьшить движение», паузой и
/// сама собой, когда активных связей нет.
struct WorkflowEdgeLayer: View {
    struct Edge: Identifiable, Equatable {
        let id: String
        let from: CGPoint
        let to: CGPoint
        var style: WorkflowEdgeStyle = .normal
        var sourceSide: WorkflowPortGeometry.Side? = nil
        var targetSide: WorkflowPortGeometry.Side? = nil
        var label: String? = nil
    }

    let edges: [Edge]
    var orientation: WorkflowEdgePath.Orientation = .vertical
    var animated: Bool = true
    var paused: Bool = false

    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private var animates: Bool {
        animated && !paused && !reduceMotion && edges.contains { $0.style == .active }
    }

    @ScaledMetric(relativeTo: .caption2) private var labelSize = TFTextStyle.caption.baseSize

    private func path(for edge: Edge) -> Path {
        if let sourceSide = edge.sourceSide, let targetSide = edge.targetSide {
            return WorkflowEdgePath.path(from: edge.from, to: edge.to,
                                         sourceSide: sourceSide, targetSide: targetSide)
        }
        return WorkflowEdgePath.path(from: edge.from, to: edge.to, orientation: orientation)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !animates)) { timeline in
            Canvas { context, _ in
                let phase = animates
                    ? -CGFloat(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6)) * 32
                    : 0
                for edge in edges {
                    let path = path(for: edge)
                    context.stroke(path, with: .color(Color.tfText.opacity(0.04)),
                                   style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    context.stroke(path, with: .color(edge.style.color),
                                   style: StrokeStyle(lineWidth: edge.style.width, lineCap: .round))
                    if animates, edge.style == .active {
                        context.stroke(path, with: .color(Color.tfBlue),
                                       style: StrokeStyle(lineWidth: 2, lineCap: .round,
                                                          dash: [3, 12], dashPhase: phase))
                    }
                }
                for edge in edges {
                    guard let label = edge.label,
                          let center = path(for: edge).trimmedPath(from: 0, to: 0.5).currentPoint else { continue }
                    let group = TFTextStyle.caption.group
                    let font = TFTypeFace.saved(for: .app, group: group.rawValue)
                        .font(size: labelSize * group.multiplier, weight: .semibold)
                    let text = context.resolve(Text(label).font(font).foregroundStyle(Color.tfText))
                    let size = text.measure(in: CGSize(width: 80, height: 36))
                    let badge = CGRect(x: center.x - size.width / 2 - 5, y: center.y - size.height / 2 - 2,
                                       width: size.width + 10, height: size.height + 4)
                    context.fill(Path(roundedRect: badge, cornerRadius: 5), with: .color(Color.tfCardDeep))
                    context.draw(text, at: center)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
